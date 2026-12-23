import Foundation
import Observation

// MARK: - AccountSubscriptionStore
//
// The signed-in account's subscribed channel IDs, so Subscribe buttons can show
// "Subscribed". Loaded once per account from the subscribed-channel list, then
// updated by the buttons' own subscribe/unsubscribe calls.
@Observable
@MainActor
public final class AccountSubscriptionStore {
    public static let shared = AccountSubscriptionStore()

    /// `nil` until loaded.
    public private(set) var channelIds: Set<String>?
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

    public func contains(_ channelId: String) -> Bool {
        channelIds?.contains(channelId) == true
    }

    public func mark(_ channelId: String, subscribed: Bool) {
        if subscribed { channelIds?.insert(channelId) } else { channelIds?.remove(channelId) }
    }

    /// Forgets the IDs; they belong to the account that was signed in.
    public func removeAll() {
        loadTask?.cancel()
        loadTask = nil
        channelIds = nil
    }
}
