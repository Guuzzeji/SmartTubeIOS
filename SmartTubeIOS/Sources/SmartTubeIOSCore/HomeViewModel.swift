import Foundation
import Observation
import os

private let homeLog = ViewModelLogger(category: "Home")

// MARK: - HomeViewModel
//
// Fetches Subscriptions and Recommended shelves in parallel
// to populate the Home tab's multi-section feed.

@MainActor
@Observable
public final class HomeViewModel {

    // MARK: - Section state

    public struct SectionState: Identifiable {
        public let section: BrowseSection
        public var videos: [Video] = []
        public var isLoading: Bool = true
        public var isLoadingMore: Bool = false
        public var hasFailed: Bool = false
        public var nextPageToken: String? = nil
        public var id: String { section.id }
    }

    // MARK: - State

    public private(set) var sections: [SectionState]
    public private(set) var isRefreshing: Bool = false
    /// Timestamp of the last successful load. Used for staleness checks.
    public private(set) var loadedAt: Date? = nil
    /// Frozen snapshot of the interleaved home feed. Updated once both sections
    /// finish loading (avoiding mid-load rearrangement). Appended to during
    /// pagination without ever reordering existing items.
    public private(set) var mergedVideos: [Video] = []

    // MARK: - Shelf definitions (in display order)

    public static let shelfSections: [BrowseSection] = [
        BrowseSection(id: BrowseSection.SectionType.home.rawValue, title: "Recommended", type: .home),
        BrowseSection(
            id: BrowseSection.SectionType.subscriptions.rawValue, title: "Subscriptions", type: .subscriptions),
    ]

    /// Number of recommended videos inserted between each subscription video
    /// in the interleaved home feed.
    private static let interleaveRatio = 4

    /// `true` while either the recommended or subscriptions section is still on
    /// its initial load (no videos yet).  Used by the view to show a spinner.
    public var isLoadingAny: Bool {
        sections.contains { $0.isLoading }
    }

    /// Rebuilds `mergedVideos` from both sections' current video lists.
    /// Called once after a full load completes so mid-load arrivals never
    /// rearrange already-rendered cards.  Not called during pagination —
    /// `loadMore` appends to `mergedVideos` directly to keep positions stable.
    private func rebuildMergedVideos() {
        let recState = sections.first { $0.section.type == .home }
        let subState = sections.first { $0.section.type == .subscriptions }
        let recs = recState?.videos ?? []
        let subs = subState?.videos ?? []

        guard !subs.isEmpty else {
            var seen = Set<String>()
            let deduped = recs.filter { seen.insert($0.id).inserted }
            if deduped.count != recs.count {
                homeLog.notice(
                    "rebuildMergedVideos: recs-only dedup removed \(recs.count - deduped.count) duplicate(s) (raw=\(recs.count))"
                )
            }
            mergedVideos = deduped
            return
        }
        guard !recs.isEmpty else {
            var seen = Set<String>()
            let deduped = subs.filter { seen.insert($0.id).inserted }
            if deduped.count != subs.count {
                homeLog.notice(
                    "rebuildMergedVideos: subs-only dedup removed \(subs.count - deduped.count) duplicate(s) (raw=\(subs.count))"
                )
            }
            mergedVideos = deduped
            return
        }

        let recIds = Set(recs.map(\.id))
        let uniqueSubs = subs.filter { !recIds.contains($0.id) }

        var result: [Video] = []
        result.reserveCapacity(recs.count + uniqueSubs.count)

        var subIndex = 0
        for (i, rec) in recs.enumerated() {
            result.append(rec)
            let slot = i + 1
            if slot % Self.interleaveRatio == 0, subIndex < uniqueSubs.count {
                result.append(uniqueSubs[subIndex])
                subIndex += 1
            }
        }
        if subIndex < uniqueSubs.count {
            result.append(contentsOf: uniqueSubs[subIndex...])
        }
        // Final safety-net dedup: prevents any remaining duplicate IDs from
        // reaching ForEach, which would cause SwiftUI to render blank cells.
        var seen = Set<String>()
        let deduped = result.filter { seen.insert($0.id).inserted }
        if deduped.count != result.count {
            homeLog.notice(
                "rebuildMergedVideos: final dedup removed \(result.count - deduped.count) duplicate(s) (subs+recs raw=\(result.count))"
            )
        }
        mergedVideos = deduped
    }

    // MARK: - Dependencies

    private let api: any InnerTubeAPIProtocol
    private var loadTask: Task<Void, Never>?
    private var hideObserverTasks: [Task<Void, Never>] = []
    /// Tracks whether a non-nil auth token has been set. Used to distinguish a
    /// sign-in event (nil → non-nil) from a token refresh (non-nil → new non-nil)
    /// so that token refreshes during video playback do not trigger a feed reload.
    private var hasAuthToken: Bool = false

    public init(api: any InnerTubeAPIProtocol = InnerTubeAPI()) {
        self.api = api
        self.sections = Self.shelfSections.map { SectionState(section: $0) }
        observeFeedHideNotifications()
    }

    // MARK: - Feed hide handling

    private func observeFeedHideNotifications() {
        hideObserverTasks.append(
            Task { [weak self] in
                for await note in NotificationCenter.default.notifications(named: .hideVideoFromFeed) {
                    guard let self, let videoId = note.userInfo?["videoId"] as? String else { continue }
                    self.removeVideo(id: videoId)
                }
            })
        hideObserverTasks.append(
            Task { [weak self] in
                for await note in NotificationCenter.default.notifications(named: .hideChannelFromFeed) {
                    guard let self, let channelId = note.userInfo?["channelId"] as? String else { continue }
                    self.removeChannel(id: channelId)
                }
            })
        hideObserverTasks.append(
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: .activeChannelDidChange) {
                    guard let self, self.hasAuthToken else { continue }
                    self.load()
                }
            })
    }

    public func removeVideo(id: String) {
        for i in sections.indices {
            sections[i].videos.removeAll { $0.id == id }
        }
        mergedVideos.removeAll { $0.id == id }
    }

    public func removeChannel(id: String) {
        for i in sections.indices {
            sections[i].videos.removeAll { $0.channelId == id }
        }
        mergedVideos.removeAll { $0.channelId == id }
    }

    /// Cancels all in-flight and background work (the main load task and the
    /// feed-hide notification observers). Callers
    /// that create short-lived `HomeViewModel` instances — e.g. tests — should
    /// call this when done to avoid orphaned tasks bleeding state into later use.
    public func cancel() {
        loadTask?.cancel()
        hideObserverTasks.forEach { $0.cancel() }
    }

    // MARK: - Public API

    public func load() {
        loadTask?.cancel()
        loadedAt = nil
        isRefreshing = true
        mergedVideos = []
        for i in sections.indices {
            sections[i].videos = []
            sections[i].isLoading = true
            sections[i].isLoadingMore = false
            sections[i].hasFailed = false
            sections[i].nextPageToken = nil
        }

        loadTask = Task {
            await withTaskGroup(of: (String, [Video], String?).self) { group in
                for state in sections {
                    let sectionId = state.id
                    let type = state.section.type
                    let api = self.api
                    group.addTask {
                        let (videos, token) = await HomeViewModel.fetchVideos(type: type, api: api)
                        return (sectionId, videos, token)
                    }
                }
                for await (sectionId, videos, token) in group {
                    guard !Task.isCancelled else { break }
                    if let idx = sections.firstIndex(where: { $0.id == sectionId }) {
                        sections[idx].videos = videos
                        sections[idx].nextPageToken = token
                        sections[idx].isLoading = false
                        sections[idx].hasFailed = videos.isEmpty
                        // Show the first-arrived section immediately as a flat list so
                        // the user sees content right away.  We do NOT interleave here —
                        // that avoids re-ordering cards when the second section arrives.
                        if mergedVideos.isEmpty, !videos.isEmpty {
                            mergedVideos = videos
                        }
                    }
                }
            }
            // Both sections are now loaded. Rebuild the full interleaved list once,
            // replacing the partial first-arrived list. This is a single atomic swap
            // rather than incremental insertions, so existing card positions don't jump.
            rebuildMergedVideos()
            isRefreshing = false
            loadedAt = Date()
            homeLog.notice("load complete: merged=\(self.mergedVideos.count)")
        }
    }

    public func updateAuthToken(_ token: String?) async {
        let wasAuthenticated = hasAuthToken
        hasAuthToken = token != nil
        await api.setAuthToken(token)
        if token != nil && !wasAuthenticated {
            // Only reload on sign-in (nil → token). Token refreshes that happen
            // during video playback keep the same sign-in state and must not
            // wipe and reload the home feed.
            load()
        }
    }

    /// Refreshes both shelves if the last successful load was more than
    /// `threshold` seconds ago (default 15 min). No-op while loading.
    public func refreshIfStale(threshold: TimeInterval = 15 * 60) {
        guard !isRefreshing else { return }
        let age = loadedAt.map { Date().timeIntervalSince($0) } ?? .infinity
        guard age > threshold else { return }
        let ageDesc = age.isFinite ? "\(Int(age))s" : "never loaded"
        homeLog.notice("refreshIfStale: age=\(ageDesc) — reloading shelves")
        load()
    }

    // MARK: - Pagination

    public func loadMore(sectionId: String) {
        guard let idx = sections.firstIndex(where: { $0.id == sectionId }),
            let token = sections[idx].nextPageToken,
            !sections[idx].isLoadingMore,
            !sections[idx].isLoading
        else { return }
        sections[idx].isLoadingMore = true
        let type = sections[idx].section.type
        Task {
            let (newVideos, nextToken) = await HomeViewModel.fetchMoreVideos(type: type, token: token, api: api)
            if let idx = sections.firstIndex(where: { $0.id == sectionId }) {
                // Use a growing set so IDs that appear multiple times within
                // newVideos itself (same page returning the same video twice)
                // are also caught — not just duplicates against existing videos.
                var seenIds = Set(sections[idx].videos.map(\.id))
                let deduplicated = newVideos.filter { seenIds.insert($0.id).inserted }
                sections[idx].videos.append(contentsOf: deduplicated)
                // NOTE: Do NOT sort after appending. The YouTube subscription feed API
                // returns pages in reverse-chronological order — page N+1 videos are
                // always older than page N. Sorting the entire array after each append
                // reorders existing items in SwiftUI's ForEach / mergedVideos interleave,
                // which breaks the LazyVGrid scroll position (content shifts under the
                // user's offset, making previously-seen cards reappear and the list
                // appear to jump back).
                //
                // Stable-append to mergedVideos: only add videos not already present,
                // preserving all existing card positions.
                let existingMergedIds = Set(mergedVideos.map(\.id))
                let newForMerged = deduplicated.filter { !existingMergedIds.contains($0.id) }
                mergedVideos.append(contentsOf: newForMerged)
                sections[idx].nextPageToken = nextToken
                sections[idx].isLoadingMore = false
            }
        }
    }

    /// Called by the merged home feed when the user scrolls near the bottom.
    /// Pages both the recommended and subscriptions sections simultaneously so
    /// the interleaved list keeps growing evenly.
    public func loadMoreMerged() {
        for state in sections where state.section.type == .home || state.section.type == .subscriptions {
            loadMore(sectionId: state.id)
        }
    }

    // MARK: - Private fetch helpers

    /// Non-isolated so child tasks run on the global executor and network
    /// calls can overlap.
    private static func fetchVideos(
        type: BrowseSection.SectionType, api: any InnerTubeAPIProtocol
    ) async -> ([Video], String?) {
        do {
            switch type {
            case .subscriptions:
                let group = try await api.fetchSubscriptions()
                homeLog.notice("fetchVideos subs: total=\(group.videos.count)")
                return (Array(group.videos.prefix(InnerTubeClients.maxVideoResults)), group.nextPageToken)
            case .home:
                let rows = try await api.fetchHomeRows()
                let token = rows.last(where: { $0.nextPageToken != nil })?.nextPageToken
                var seen = Set<String>()
                let deduped = rows.flatMap(\.videos).filter { seen.insert($0.id).inserted }
                homeLog.notice("fetchVideos home: total=\(deduped.count)")
                if deduped.isEmpty {
                    // Home feed empty (no watch history / feedNudgeRenderer) — fall back to popular
                    let popular = try await api.search(query: "popular")
                    return (popular.videos, popular.nextPageToken)
                }
                return (Array(deduped.prefix(InnerTubeClients.maxVideoResults)), token)
            default:
                return ([], nil)
            }
        } catch {
            homeLog.error("HomeViewModel fetch \(String(describing: type)): \(error.localizedDescription)")
            return ([], nil)
        }
    }

    private static func fetchMoreVideos(
        type: BrowseSection.SectionType, token: String, api: any InnerTubeAPIProtocol
    ) async -> ([Video], String?) {
        do {
            switch type {
            case .subscriptions:
                let group = try await retryWithBackoff(label: "HomeVM.subs") {
                    try await api.fetchSubscriptions(continuationToken: token)
                }
                homeLog.notice("fetchMoreVideos subs: total=\(group.videos.count)")
                return (group.videos, group.nextPageToken)
            case .home:
                let rows = try await retryWithBackoff(label: "HomeVM.home") {
                    try await api.fetchHomeRows(continuationToken: token)
                }
                let nextToken = rows.last(where: { $0.nextPageToken != nil })?.nextPageToken
                // Dedup within the page — YouTube can return the same video ID
                // in multiple shelves of the same continuation response.
                var seen = Set<String>()
                let deduped = rows.flatMap(\.videos).filter { seen.insert($0.id).inserted }
                return (deduped, nextToken)
            default:
                return ([], nil)
            }
        } catch {
            homeLog.error("HomeViewModel loadMore \(String(describing: type)): \(error.localizedDescription)")
            return ([], nil)
        }
    }
}
