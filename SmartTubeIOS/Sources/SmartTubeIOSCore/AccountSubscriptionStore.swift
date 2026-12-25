import Foundation
import Observation

// MARK: - AccountSubscriptionStore
//
// The signed-in account's subscriptions, so Subscribe buttons can show "Subscribed".
// Two sources: each channel's own subscribe-button state (`mark`, authoritative), and
// a list loaded once per account from the subscription feed, which only names
// channels with recent videos, some by @handle. The list is the fallback.
@Observable
@MainActor
public final class AccountSubscriptionStore {
    public static let shared = AccountSubscriptionStore()

    /// `nil` until loaded.
    public private(set) var channelIds: Set<String>?
    /// Per-channel state from YouTube's subscribe button or the user's own taps.
    private var states: [String: Bool] = [:]
    private var loadTask: Task<Void, Never>?

    init() {}

    /// Loads the IDs once; concurrent callers share one fetch. A failed fetch leaves
    /// `channelIds` `nil` so the next call retries.
    // ponytail: never refreshed while signed in, so a subscription made on another
    // device shows after relaunch; reload on Subscriptions refresh if that bites.
    public func loadIfNeeded(_ fetch: @escaping @Sendable () async throws -> [Channel]) async {
        guard channelIds == nil else { return }
        if loadTask == nil {
            loadTask = Task {
                let channels = try? await fetch()
                // Cancelled by `removeAll`: the result belongs to the previous account.
                guard !Task.isCancelled else { return }
                if let channels { channelIds = Set(channels.map(\.id)) }
                loadTask = nil
            }
        }
        await loadTask?.value
    }

    /// Seeds the IDs from a list already fetched elsewhere (Account > Channels), so later
    /// `mark` calls change `channelIds` and observers see the subscription change.
    public func seedIfNeeded(_ channels: [Channel]) {
        guard channelIds == nil, !channels.isEmpty else { return }
        channelIds = Set(channels.map(\.id))
    }

    /// `handle` matches list entries the feed named by @handle.
    public func contains(_ channelId: String, handle: String? = nil) -> Bool {
        if let state = states[channelId] { return state }
        guard let channelIds else { return false }
        return channelIds.contains(channelId) || handle.map(channelIds.contains) == true
    }

    /// Whether `contains` has anything to go on for this channel yet.
    public func isKnown(_ channelId: String) -> Bool {
        states[channelId] != nil || channelIds != nil
    }

    public func mark(_ channelId: String, subscribed: Bool) {
        states[channelId] = subscribed
        if subscribed { channelIds?.insert(channelId) } else { channelIds?.remove(channelId) }
    }

    /// Forgets the IDs; they belong to the account that was signed in.
    public func removeAll() {
        loadTask?.cancel()
        loadTask = nil
        channelIds = nil
        states = [:]
    }
}
