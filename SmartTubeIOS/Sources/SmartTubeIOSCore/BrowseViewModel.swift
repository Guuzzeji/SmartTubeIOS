import Foundation
import Observation
import os

private let browseLog = ViewModelLogger(category: "Browse")

// MARK: - BrowseError

public enum BrowseError: LocalizedError {
    case timeout

    public var errorDescription: String? {
        switch self {
        case .timeout:
            return "The feed took too long to load. Check your connection and try again."
        }
    }
}

// MARK: - BrowseViewModel
//
// Drives the main browse screen.  Mirrors the Android `BrowsePresenter`.

@MainActor
@Observable
public final class BrowseViewModel {

    // MARK: - State

    public private(set) var sections: [BrowseSection] = BrowseSection.defaultSections
    public private(set) var currentSection: BrowseSection = BrowseSection.defaultSections[0]
    public private(set) var videoGroups: [VideoGroup] = []
    /// Populated when the current section is `.channels`; empty for all other sections.
    public private(set) var subscribedChannels: [Channel] = []
    public private(set) var isLoading: Bool = false
    /// True while a pagination (loadMore) request is in flight. Distinct from `isLoading`,
    /// which covers the initial/refresh fetch. Keeping these separate prevents the preload
    /// cache work that follows the initial fetch from blocking subsequent loadMore calls.
    private var isLoadingMore: Bool = false
    public var error: Error?
    /// True when the current section requires authentication and the user is not signed in.
    public private(set) var isAuthRequired: Bool = false
    /// Keeps track of Most Relevant shelf videos
    public private(set) var mostRelevantVideos: [Video] = []
    /// Timestamp of the last successful content fetch for the current section.
    /// Used to detect stale feeds after the app returns from background.
    public private(set) var loadedAt: Date? = nil
    /// A video to open immediately via deeplink / URL interception.
    /// Cleared by the UI after the player is presented.
    public var deepLinkedVideo: Video?
    /// Called with the Home page's videos after each successful Home load (empty when
    /// signed out). The iOS app uses it to refresh the Home Screen widget (task #353).
    @ObservationIgnored public var onHomeLoaded: (@MainActor ([Video]) -> Void)?

    // MARK: - Dependencies

    private let api: any InnerTubeAPIProtocol
    private let localHistory: LocalWatchHistoryStore
    private let videoStates: VideoStateStore
    private let watchLaterMembership: WatchLaterMembershipStore
    private var fetchTask: Task<Void, Never>?
    private var enrichTask: Task<Void, Never>?
    /// When `false`, the History section returns empty content rather than fetching from YouTube.
    private var historyEnabled: Bool = true
    /// The search the feed's continuation token belongs to, nil while the section's own
    /// pages are showing. One of the section's `endlessSearchQueries` takes over once those
    /// pages run out (or signed-out Recommended gets no home feed); pagination then goes
    /// through `/search`, not `/browse`.
    private var searchQuery: String?
    /// Index into `endlessSearchQueries` of the search to start when the current one runs out.
    private var nextSearchIndex = 0
    /// True when a non-nil auth token has been set via updateAuthToken(_:).
    /// Used to select between the authenticated YouTube endpoints and the local RSS feed path.
    private var hasAuthToken: Bool = false
    private var settingsProvider: (any BrowseSettingsProviding)?
    private var hideObserverTasks: [Task<Void, Never>] = []
    /// Featured: the newest shown videos, the seeds of the next recommendations (bounded).
    private var seedPool: [Video] = []
    /// Featured: related videos fetched but not shown yet (bounded).
    private var relatedBuffer: [Video] = []
    /// Featured: the background refill in flight, if any.
    private var refillTask: Task<Void, Never>?
    /// Featured: random videos of the feed being refreshed, kept as extra seeds.
    private var refreshSeeds: [Video] = []

    public init(
        api: any InnerTubeAPIProtocol = InnerTubeAPI(), initialSection: BrowseSection? = nil,
        localHistory: LocalWatchHistoryStore = .shared,
        videoStates: VideoStateStore = .shared,
        watchLaterMembership: WatchLaterMembershipStore = .shared
    ) {
        self.localHistory = localHistory
        self.videoStates = videoStates
        self.watchLaterMembership = watchLaterMembership
        self.api = api
        if let initial = initialSection {
            // Ensure the initial section appears in the picker list.
            if !sections.contains(initial) {
                sections = [initial] + sections
            }
            currentSection = initial
        }
        observeFeedHideNotifications()
    }

    // MARK: - Feed hide handling

    private func observeFeedHideNotifications() {
        hideObserverTasks.append(
            Task { [weak self] in
                for await note in NotificationCenter.default.notifications(named: .hideVideoFromFeed) {
                    guard let self else { return }
                    guard let videoId = note.userInfo?["videoId"] as? String else { continue }
                    self.removeVideo(id: videoId)
                }
            })
        hideObserverTasks.append(
            Task { [weak self] in
                for await note in NotificationCenter.default.notifications(named: .watchLaterDidChange) {
                    guard let self else { return }
                    guard let videoId = note.userInfo?["videoId"] as? String else { continue }
                    self.applyWatchLaterChange(videoId: videoId, added: note.userInfo?["added"] as? Bool ?? false)
                }
            })
        hideObserverTasks.append(
            Task { [weak self] in
                for await note in NotificationCenter.default.notifications(named: .hideChannelFromFeed) {
                    guard let self else { return }
                    guard let channelId = note.userInfo?["channelId"] as? String else { continue }
                    self.removeChannel(id: channelId)
                }
            })
        hideObserverTasks.append(
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: .activeChannelDidChange) {
                    guard let self else { return }
                    guard self.hasAuthToken else { continue }
                    self.loadContent(refresh: true, source: "channelSwitch")
                }
            })
    }

    public func removeVideo(id: String) {
        for i in videoGroups.indices {
            videoGroups[i].videos.removeAll { $0.id == id }
        }
    }

    /// Keeps an open Watch Later section in step with adds/removes made in this app, instead
    /// of waiting for a refresh (and YouTube's index) — #157.
    func applyWatchLaterChange(videoId: String, added: Bool) {
        guard currentSection.type == .watchLater else { return }
        if !added {
            removeVideo(id: videoId)
            return
        }
        guard let video = watchLaterMembership.savedVideo(videoId),
            !videoGroups.contains(where: { $0.videos.contains { $0.id == videoId } })
        else { return }
        if videoGroups.isEmpty {
            videoGroups = [VideoGroup(title: BrowseSection.SectionType.watchLater.defaultTitle, videos: [video])]
        } else {
            videoGroups[0].videos.insert(video, at: 0)
        }
    }

    public func removeChannel(id: String) {
        for i in videoGroups.indices {
            videoGroups[i].videos.removeAll { $0.channelId == id }
        }
    }

    // MARK: - Section selection

    public func select(section: BrowseSection) {
        guard section != currentSection else {
            browseLog.notice("select: already on section \(section.title) — ignored")
            return
        }
        let fromTitle = currentSection.title
        browseLog.notice("select: switching to \(section.title) from \(fromTitle)")
        currentSection = section
        loadContent(for: section, refresh: true, source: "select")
    }

    /// Reloads the given section unconditionally, bypassing the same-section guard in `select`.
    /// Use this to retry a failed/empty fetch or to recover from an observation gap.
    public func reload(section: BrowseSection) {
        browseLog.notice("reload: forcing refresh of \(section.title)")
        currentSection = section
        loadContent(for: section, refresh: true, source: "reload")
    }

    /// Rebuilds the visible sections list from settings.
    /// Call this when AppSettings.enabledSections changes.
    public func configureSections(_ enabledTypes: [BrowseSection.SectionType]) {
        let allSections = BrowseSection.allSections
        let ordered = enabledTypes.compactMap { type in allSections.first { $0.type == type } }
        sections = ordered.isEmpty ? BrowseSection.defaultSections : ordered
        // If current section is no longer in the list, switch to first
        if !sections.contains(currentSection), let first = sections.first {
            currentSection = first
        }
    }

    // MARK: - Loading

    /// `keepContent` (pull to refresh, foreground refresh): the old feed stays on screen
    /// until the new response replaces it, instead of blanking to the skeleton.
    public func loadContent(
        for section: BrowseSection? = nil, refresh: Bool = false, keepContent: Bool = false,
        source: String = "unknown"
    ) {
        let target = section ?? currentSection
        let chCount = subscribedChannels.count
        let vCount = videoGroups.flatMap(\.videos).count
        let loading = isLoading
        browseLog.notice(
            "loadContent source=\(source) section=\(target.title) refresh=\(refresh) channels=\(chCount) videos=\(vCount) loading=\(loading)"
        )
        if refresh {
            if target.type == .home {
                refreshSeeds = Array(videoGroups.flatMap(\.videos).shuffled().prefix(FeedTuning.refreshSeeds))
            }
            if !keepContent {
                videoGroups = []
                subscribedChannels = []
            }
            loadedAt = nil
            enrichTask?.cancel()
            enrichTask = nil
        }
        // UI-testing synchronous inject: when `--uitesting-inject-recommended-ids=<ids>`
        // is present and the target section is `.recommended`, populate videoGroups
        // immediately on the main actor without an async fetch. This avoids race
        // conditions between the Task scheduling / cancellation and the view update.
        if target.type == .recommended,
            let arg = ProcessInfo.processInfo.arguments.first(where: {
                $0.hasPrefix("--uitesting-inject-recommended-ids=")
            })
        {
            let raw = String(arg.dropFirst("--uitesting-inject-recommended-ids=".count))
            let ids = raw.split(separator: ",").map(String.init).filter { !$0.isEmpty }
            if !ids.isEmpty {
                isAuthRequired = false
                searchQuery = nil
                nextSearchIndex = 0
                isLoading = false
                // Use .row layout (eager HStack inside ScrollView(.horizontal)) so all cards
                // are always rendered in the accessibility tree on iOS 26. LazyVGrid (.grid)
                // uses lazy rendering and its items do not appear in the XCTest accessibility tree.
                // Create 5 rows so the vertical scroll view has enough content for scroll-position
                // tests to swipe and move rows off-screen.
                videoGroups = (0..<5).map { rowIdx in
                    let rowVideos = ids.enumerated().map { i, id in
                        Video(
                            id: rowIdx == 0 ? id : "\(id)-\(rowIdx)",
                            title: id, channelTitle: "Test Channel")
                    }
                    return VideoGroup(
                        title: rowIdx == 0 ? "Recommended" : nil,
                        videos: rowVideos, layout: .row)
                }
                browseLog.notice("UI-testing inject: populated \(ids.count) recommended videos synchronously")
                return
            }
        }
        fetchTask?.cancel()
        isLoading = true  // synchronous: the view never sees an idle, empty frame before the task runs (QA-043)
        fetchTask = Task { await fetchSection(target) }
    }

    /// Signed out there is no home feed. Featured seeds from the followed channels' newest
    /// uploads instead. With no follows and no history it falls back to the Popular topics
    /// round-robin, a single page whose pagination moves on to the endless search.
    private func signedOutFeatured() async throws -> [VideoGroup] {
        let followed = await LocalSubscriptionFeedService.shared.fetchFeed(api: api)
        if !followed.isEmpty {
            return await featuredFirstPage(Array(followed.prefix(FeedTuning.featuredSeedCount)))
        }
        async let music = api.fetchMusic()
        async let gaming = api.fetchGaming()
        async let sports = api.fetchSports()
        let lists = [try? await music, try? await gaming, try? await sports].compactMap { $0?.videos }
        var mixed: [Video] = []
        for index in 0..<(lists.map(\.count).max() ?? 0) {
            for list in lists where index < list.count { mixed.append(list[index]) }
        }
        if mixed.isEmpty, let query = takeNextSearchQuery(for: .home) {
            return [try await api.search(query: query)]
        }
        return [VideoGroup(title: BrowseSection.SectionType.home.defaultTitle, videos: deduplicated(mixed))]
    }

    // MARK: - Featured recommendation loop
    //
    // Featured is a loop over YouTube's own "related videos": every video shown goes into a
    // bounded seed pool; each page picks random seeds, fetches their `/next` related lists
    // concurrently, shapes them (dedup, hide watched, channel cap) and appends them. Related
    // videos not shown yet wait in a bounded buffer that is refilled in the background, so a
    // page is normally ready before the user reaches the end of the feed.

    /// The first page: `videos` (the home tiles, or followed uploads) shown at once, then each
    /// followed by `FeedTuning.relatedPerSeedOnFirstPage` of its related videos. The rest of
    /// the related videos go to the buffer. Local history and the pre-refresh picks also seed.
    private func featuredFirstPage(_ videos: [Video]) async -> [VideoGroup] {
        relatedBuffer = []
        seedPool = []
        let shown = await shapedFeaturedRows([VideoGroup(videos: videos)]).flatMap(\.videos)
        videoGroups = [VideoGroup(videos: shown)]  // visible while the related lists load
        var seeds = shown + refreshSeeds
        refreshSeeds = []
        seeds += localHistory.entries.prefix(FeedTuning.historySeeds).map(\.video)
        let related = await fetchRelated(for: seeds)
        guard !Task.isCancelled else { return videoGroups }
        var page: [Video] = []
        var leftovers: [[Video]] = []
        for seed in seeds {
            if shown.contains(where: { $0.id == seed.id }) { page.append(seed) }
            let list = related[seed.id] ?? []
            page += list.prefix(FeedTuning.relatedPerSeedOnFirstPage)
            leftovers.append(Array(list.dropFirst(FeedTuning.relatedPerSeedOnFirstPage)))
        }
        let shaped = await shapedFeaturedRows([VideoGroup(videos: page)]).flatMap(\.videos)
        rememberShown(shaped)
        await buffer(roundRobin(leftovers), excluding: Set(shaped.map(\.id)))
        browseLog.notice(
            "featured first page: \(videos.count) seeds → \(shaped.count) videos, buffer=\(self.relatedBuffer.count)")
        return [VideoGroup(videos: shaped)]
    }

    /// The next page of Featured: `FeedTuning.featuredPageSize` videos from the buffer, refilled
    /// first when it runs low. Returns false when the pool has nothing left to recommend.
    private func appendFeaturedPage() async -> Bool {
        if let refill = refillTask { await refill.value }  // a prefetch in flight is the refill
        if relatedBuffer.count < FeedTuning.featuredPageSize { await refillBuffer() }
        guard !Task.isCancelled, !relatedBuffer.isEmpty else { return false }
        let page = Array(relatedBuffer.prefix(FeedTuning.featuredPageSize))
        relatedBuffer.removeFirst(page.count)
        rememberShown(page)
        videoGroups.append(VideoGroup(videos: page))
        browseLog.notice("featured page: +\(page.count) videos, buffer=\(self.relatedBuffer.count)")
        prefetchFeaturedIfLow()
        return true
    }

    /// Fetches related videos for `FeedTuning.seedsPerRefill` random seeds and buffers them.
    private func refillBuffer() async {
        let seeds = Array(seedPool.shuffled().prefix(FeedTuning.seedsPerRefill))
        guard !seeds.isEmpty else { return }
        let related = await fetchRelated(for: seeds)
        guard !Task.isCancelled else { return }
        let shownIds = Set(videoGroups.flatMap(\.videos).map(\.id))
        await buffer(roundRobin(seeds.map { related[$0.id] ?? [] }), excluding: shownIds)
    }

    /// Starts a background refill when the buffer is below one page and none is running.
    private func prefetchFeaturedIfLow() {
        guard relatedBuffer.count < FeedTuning.featuredPageSize, refillTask == nil else { return }
        refillTask = Task { [weak self] in
            await self?.refillBuffer()
            self?.refillTask = nil
        }
    }

    /// Shapes `videos` against `excluding` and what is already buffered, then appends them to
    /// the buffer, dropping the oldest past `FeedTuning.relatedBufferMax`.
    private func buffer(_ videos: [Video], excluding: Set<String>) async {
        let existing = excluding.union(relatedBuffer.map(\.id))
        let fresh = await shapedFeaturedRows([VideoGroup(videos: videos)], existingIds: existing).flatMap(\.videos)
        relatedBuffer += fresh
        if relatedBuffer.count > FeedTuning.relatedBufferMax {
            relatedBuffer.removeFirst(relatedBuffer.count - FeedTuning.relatedBufferMax)
        }
    }

    /// Adds shown videos to the seed pool, keeping only the newest `FeedTuning.seedPoolSize`.
    private func rememberShown(_ videos: [Video]) {
        seedPool += videos
        if seedPool.count > FeedTuning.seedPoolSize { seedPool.removeFirst(seedPool.count - FeedTuning.seedPoolSize) }
    }

    /// `/next` for every seed concurrently; seeds that fail are left out.
    private func fetchRelated(for seeds: [Video]) async -> [String: [Video]] {
        let api = api
        return await withTaskGroup(of: (String, [Video])?.self) { group in
            for seed in seeds {
                group.addTask {
                    guard let info = try? await api.fetchNextInfo(videoId: seed.id) else { return nil }
                    return (seed.id, info.relatedVideos.filter { $0.id != seed.id })
                }
            }
            var related: [String: [Video]] = [:]
            for await pair in group {
                if let (id, videos) = pair { related[id] = videos }
            }
            return related
        }
    }

    /// One video from each list in turn, so a page mixes every seed's recommendations.
    private func roundRobin(_ lists: [[Video]]) -> [Video] {
        var mixed: [Video] = []
        for index in 0..<(lists.map(\.count).max() ?? 0) {
            for list in lists where index < list.count { mixed.append(list[index]) }
        }
        return mixed
    }

    /// One pass over a page of Featured rows: drops ids already in `existingIds` or earlier in
    /// the page, watched videos when the setting is on, and a channel's videos past
    /// `FeedTuning.maxVideosPerChannelPerPage`. Rows left empty are removed.
    private func shapedFeaturedRows(_ rows: [VideoGroup], existingIds: Set<String> = []) async -> [VideoGroup] {
        let hideWatched = settingsProvider?.hideWatchedVideos ?? false
        let threshold = settingsProvider?.hideWatchedThreshold ?? 1
        var seen = existingIds
        var perChannel: [String: Int] = [:]
        var shaped: [VideoGroup] = []
        for var row in rows {
            var kept: [Video] = []
            for video in row.videos {
                guard seen.insert(video.id).inserted else { continue }
                if hideWatched {
                    let local = await videoStates.state(for: video.id)?.watchedFraction ?? 0
                    if video.isWatched(threshold: threshold) || local >= threshold { continue }
                }
                if let channelId = video.channelId {
                    perChannel[channelId, default: 0] += 1
                    if perChannel[channelId, default: 0] > FeedTuning.maxVideosPerChannelPerPage { continue }
                }
                kept.append(video)
            }
            row.videos = kept
            if !kept.isEmpty { shaped.append(row) }
        }
        return shaped
    }

    /// Waits for the current load or pagination task. Lets tests await instead of sleeping.
    func awaitFetch() async { await fetchTask?.value }

    public func loadMoreIfNeeded(lastVideo: Video) {
        // Paging starts once one of the last `FeedTuning.prefetchDistance` videos is on screen,
        // so the next page is normally appended before the user reaches the end.
        guard
            videoGroups.flatMap(\.videos).suffix(FeedTuning.prefetchDistance).contains(where: { $0.id == lastVideo.id }
            ),
            hasMorePages,
            !isLoadingMore,
            !isLoading  // a refresh in flight replaces the feed; paging it would race that
        else {
            let hasToken = hasMorePages
            browseLog.notice(
                "loadMore skipped: section=\(currentSection.title) isLoading=\(isLoading) isLoadingMore=\(isLoadingMore) hasMore=\(hasToken)"
            )
            return
        }
        browseLog.notice(
            "loadMore triggered: section=\(currentSection.title) currentCount=\(videoGroups.first?.videos.count ?? 0)")
        isLoadingMore = true  // synchronous guard — prevents duplicate pagination tasks before the Task body runs
        error = nil  // a failed page shows a retry footer; retrying hides it
        fetchTask = Task { await fetchNextPage(for: currentSection) }
    }

    /// A continuation token, or an endless feed with a search still to start (the feed
    /// ends once its last search runs out).
    private var hasMorePages: Bool {
        videoGroups.last?.nextPageToken != nil || !seedPool.isEmpty
            || nextSearchIndex < currentSection.type.endlessSearchQueries.count
    }

    /// Refreshes the current section's feed if the last successful fetch was more than
    /// `threshold` seconds ago (default 15 min). No-op while a fetch is already in flight.
    /// A feed that never loaded is left to its view's first load (cold launch ran it twice).
    public func refreshIfStale(threshold: TimeInterval = 15 * 60) {
        guard !isLoading, let loadedAt else { return }
        let age = Date().timeIntervalSince(loadedAt)
        guard age > threshold else { return }
        browseLog.notice(
            "refreshIfStale: age=\(Int(age))s > threshold=\(Int(threshold))s — refreshing \(currentSection.title)")
        loadContent(refresh: true, keepContent: true, source: "refreshIfStale")
    }

    /// Update whether history is enabled. If currently on the history section, reloads it.
    public func updateHistoryEnabled(_ enabled: Bool) {
        guard historyEnabled != enabled else { return }
        historyEnabled = enabled
        if currentSection.type == .history {
            loadContent(refresh: true, source: "updateHistoryEnabled")
        }
    }

    public func setSettingsProvider(_ settingsProvider: any BrowseSettingsProviding) {
        self.settingsProvider = settingsProvider
    }

    // MARK: - Auth

    /// Triggers a content reload when signing in or out; a refreshed token for the same
    /// session (hourly) only reaches the API. Account switches pass through a nil token
    /// (`prepareForAccountChange`) and reload on `.activeChannelDidChange`.
    /// Sets the token on the API first so that the fetch always runs authenticated.
    public func updateAuthToken(_ token: String?) async {
        let wasAuthenticated = hasAuthToken
        hasAuthToken = token != nil
        await api.setAuthToken(token)
        guard hasAuthToken != wasAuthenticated else { return }
        if token != nil {
            // Signed in — reload everything
            loadContent(refresh: true, source: "updateAuthToken")
        } else if wasAuthenticated {
            // Signed out — reload auth-gated sections (and Featured's personal Home) to show
            // local / signed-out content instead
            let authSections: Set<BrowseSection.SectionType> = [.home, .subscriptions, .channels]
            if authSections.contains(currentSection.type) {
                loadContent(refresh: true, source: "updateAuthToken.signOut")
            }
        }
    }

    /// Signed in, but the token refresh failed so no token is coming: load what the
    /// session can get (signed-out content, or the load-failed state with Try again)
    /// rather than waiting on the skeleton. No-op once something is loaded or loading.
    public func authTokenUnavailable() {
        guard !hasAuthToken, videoGroups.isEmpty, !isLoading else { return }
        loadContent(source: "authTokenUnavailable")
    }

    // MARK: - Private fetching

    private static var fetchTimeoutSeconds: TimeInterval {
        ProcessInfo.processInfo.arguments.contains("--uitesting-extended-fetch-timeout") ? 60 : 20
    }

    private func fetchSection(_ section: BrowseSection) async {
        isLoading = true
        error = nil
        // A cancelled fetch was replaced; the newer one owns isLoading (QA-063, QA-065).
        defer { if !Task.isCancelled { isLoading = false } }
        browseLog.notice("Fetching section: \(section.title) (\(String(describing: section.type)))")
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask { try await self.fetchSectionBody(section) }
                group.addTask {
                    try await Task.sleep(for: .seconds(Self.fetchTimeoutSeconds))
                    throw BrowseError.timeout
                }
                try await group.next()
                group.cancelAll()
            }
        } catch {
            if !Task.isCancelled {
                let authSections: Set<BrowseSection.SectionType> = [.subscriptions, .history, .playlists, .channels]
                if let apiErr = error as? APIError,
                    case .httpError(let code) = apiErr,
                    (code == 401 || code == 403),
                    authSections.contains(section.type)
                {
                    isAuthRequired = true
                    browseLog.notice("Auth required for \(section.title) (HTTP \(code))")
                } else {
                    isAuthRequired = false
                    if case BrowseError.timeout = error {
                        browseLog.error("⏱ \(section.title) timed out after \(Int(Self.fetchTimeoutSeconds))s")
                    } else {
                        browseLog.error("❌ \(section.title) error: \(String(describing: error))")
                    }
                    self.error = error
                }
            }
        }
    }

    private func fetchSectionBody(_ section: BrowseSection) async throws {
        searchQuery = nil
        nextSearchIndex = 0
        refillTask?.cancel()
        refillTask = nil
        seedPool = []
        relatedBuffer = []
        switch section.type {

        case .home:
            // Signed out there is no home feed: skip the round trip that would come back empty.
            let rows = hasAuthToken ? try await api.fetchHomeRows() : []
            if !Task.isCancelled {
                if rows.flatMap({ $0.videos }).isEmpty {
                    isAuthRequired = true
                    videoGroups = try await signedOutFeatured()
                } else {
                    isAuthRequired = false
                    videoGroups = await featuredFirstPage(rows.flatMap(\.videos))
                }
                // Signed out, Home shows a sign-in prompt over a "popular" search fallback;
                // the widget gets nothing (and clears) rather than those search results.
                onHomeLoaded?(isAuthRequired ? [] : videoGroups.flatMap(\.videos))
            }

        case .recommended:
            // UI-testing injection: bypass the network fetch when
            // `--uitesting-inject-recommended-ids=<id1,id2,...>` is present.
            // Allows Recommended chip tests to run on unauthenticated parallel
            // simulator clones without auth or visitor-session dependency.
            if let arg = ProcessInfo.processInfo.arguments.first(where: {
                $0.hasPrefix("--uitesting-inject-recommended-ids=")
            }) {
                let raw = String(arg.dropFirst("--uitesting-inject-recommended-ids=".count))
                let ids = raw.split(separator: ",").map(String.init).filter { !$0.isEmpty }
                guard !ids.isEmpty, !Task.isCancelled else { break }
                let videos = ids.map { Video(id: $0, title: $0, channelTitle: "Test Channel") }
                isAuthRequired = false
                videoGroups = [VideoGroup(title: "Recommended", videos: videos)]
                break
            }
            let group = try await api.fetchHome()
            if !Task.isCancelled {
                if group.videos.isEmpty {
                    isAuthRequired = true
                    let popular = try await api.search(query: takeNextSearchQuery(for: section.type) ?? "popular")
                    browseLog.notice(
                        "Recommended: home feed empty, using search fallback (nextToken=\(popular.nextPageToken != nil))"
                    )
                    var deduped = popular
                    deduped.videos = deduplicated(popular.videos)
                    videoGroups = [deduped]
                } else {
                    isAuthRequired = false
                    var deduped = group
                    deduped.videos = deduplicated(group.videos)
                    videoGroups = [deduped]
                }
            }

        case .subscriptions:
            if hasAuthToken {
                let group = try await api.fetchSubscriptions()
                if !Task.isCancelled {
                    isAuthRequired = group.videos.isEmpty
                    mostRelevantVideos = group.videos.filter(\.isMostRelevant)
                    let initialLoad = group.videos.map {
                        "id=\($0.id),isMostRelevant=\($0.isMostRelevant)"
                    }
                    browseLog.debug("fetchSectionBody fetchSubscriptions initialLoad=\(initialLoad)")
                    let hideMostRelevantSection = settingsProvider?.hideMostRelevantSection ?? false
                    var deduped = group
                    deduped.videos =
                        hideMostRelevantSection
                        ? group.videos.filter { !$0.isMostRelevant }
                        : deduplicated(group.videos)
                    deduped.videos = deduped.videos.sorted {
                        ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast)
                    }
                    videoGroups = deduped.videos.isEmpty ? [] : [deduped]
                }
            } else {
                let videos = await LocalSubscriptionFeedService.shared.fetchFeed(api: api)
                if !Task.isCancelled {
                    isAuthRequired = false
                    let deduped = deduplicated(videos)
                        .sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
                    videoGroups = deduped.isEmpty ? [] : [VideoGroup(title: "Subscriptions", videos: deduped)]
                }
            }

        case .history:
            guard historyEnabled else {
                if !Task.isCancelled {
                    videoGroups = []
                    isAuthRequired = false
                }
                return
            }
            // #150: YouTube doesn't reliably credit watches to the account for device-code
            // sign-in, so the app keeps its own on-device history and shows it first, followed by whatever the account
            // history returns (best-effort — signed-out/failed fetches just yield local).
            let local = localHistory.videos
            let remote: VideoGroup? = try? await api.fetchHistory()
            if !Task.isCancelled {
                let localIds = Set(local.map(\.id))
                var group = remote ?? VideoGroup(title: "History", videos: [])
                group.videos = local + group.videos.filter { !localIds.contains($0.id) }
                isAuthRequired = group.videos.isEmpty
                videoGroups = group.videos.isEmpty ? [] : [group]
            }

        case .playlists:
            let playlists = try await api.fetchUserPlaylists()
            if !Task.isCancelled {
                isAuthRequired = playlists.isEmpty
                // Convert PlaylistInfo list into a VideoGroup of placeholder videos
                let videos = playlists.map { pl -> Video in
                    Video(
                        id: pl.id, title: pl.title, channelTitle: pl.videoCount.map(Video.countText) ?? "",
                        thumbnailURL: pl.thumbnailURL, playlistId: pl.id)
                }
                videoGroups = videos.isEmpty ? [] : [VideoGroup(title: "Playlists", videos: videos)]
            }

        case .channels:
            if hasAuthToken {
                let channels = try await api.fetchSubscribedChannels()
                browseLog.notice("channels fetch complete: \(channels.count) channels, isCancelled=\(Task.isCancelled)")
                if !Task.isCancelled {
                    isAuthRequired = channels.isEmpty
                    subscribedChannels = channels
                    videoGroups = []
                    let chCount = subscribedChannels.count
                    let authReq = isAuthRequired
                    browseLog.notice("channels state set: subscribedChannels=\(chCount) isAuthRequired=\(authReq)")
                    // Background-enrich avatars — the guide/params approaches yield no thumbnails;
                    // fetch each channel's About tab concurrently to get the avatar URL.
                    if !channels.isEmpty {
                        enrichTask?.cancel()
                        enrichTask = Task { await self.enrichChannelAvatars() }
                    }
                }
            } else {
                let localChannels = await LocalSubscriptionStore.shared.allChannelsSortedBySubscriptionDate()
                browseLog.notice(
                    "channels (local): \(localChannels.count) followed channels sorted by subscription date, isCancelled=\(Task.isCancelled)"
                )
                if !Task.isCancelled {
                    isAuthRequired = false
                    subscribedChannels = localChannels.map { $0.toChannel() }
                    videoGroups = []
                }
            }

        case .music:
            let group = try await api.fetchMusic()
            if !Task.isCancelled { videoGroups = [group] }

        case .gaming:
            let group = try await api.fetchGaming()
            if !Task.isCancelled { videoGroups = [group] }

        case .news:
            let group = try await api.fetchNews()
            if !Task.isCancelled { videoGroups = [group] }

        case .live:
            let group = try await api.fetchLive()
            if !Task.isCancelled { videoGroups = [group] }

        case .sports:
            let group = try await api.fetchSports()
            if !Task.isCancelled { videoGroups = [group] }

        case .watchLater:
            // #125: direct "Watch Later" home tab, easier access than Library > Playlists >
            // Watch Later. Stamps playlistId = "WL" on each video (parsePlaylistVideoRenderer
            // doesn't set it) so VideoCardView's Remove/Move-to-Playlist actions work here too
            // (VideoCardView falls back to video.playlistId when its explicit currentPlaylistId
            // parameter isn't passed — this section renders through the generic BrowseView
            // grid, which doesn't thread section context per-card).
            if !hasAuthToken {
                if !Task.isCancelled {
                    isAuthRequired = true
                    videoGroups = []
                }
            } else {
                var group = try await api.fetchPlaylistVideos(playlistId: "WL", continuationToken: nil)
                // #157: a video just added via this app can be momentarily missing here —
                // YouTube's own playlist index doesn't always reflect an add immediately, so even
                // an explicit pull-to-refresh right after saving can race it. One short delayed
                // re-fetch covers that window. Only *recent* saves count: the persisted membership
                // set is never pruned and only this first page is compared, so using it would add
                // a delay + second fetch to every load for anyone with an old or deep entry.
                let justSaved = watchLaterMembership.recentlySaved(within: 120)
                let fetchedIds = Set(group.videos.map(\.id))
                if !justSaved.isEmpty, !justSaved.isSubset(of: fetchedIds), !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    if !Task.isCancelled {
                        group = try await api.fetchPlaylistVideos(playlistId: "WL", continuationToken: nil)
                    }
                }
                if !Task.isCancelled {
                    isAuthRequired = false
                    var stamped = group
                    stamped.videos = group.videos.map { video -> Video in
                        var video = video
                        video.playlistId = "WL"
                        return video
                    }
                    // Saves YouTube still hasn't indexed after the retry are shown on top from
                    // what this app saved, so they don't seem lost until a later refresh.
                    let present = Set(stamped.videos.map(\.id))
                    let missing = watchLaterMembership.recentlySavedVideos(within: 15 * 60)
                        .filter { !present.contains($0.id) }
                    stamped.videos.insert(contentsOf: missing, at: 0)
                    videoGroups = stamped.videos.isEmpty ? [] : [stamped]
                }
            }

        case .settings:
            break
        }
        if !Task.isCancelled { loadedAt = Date() }
    }

    private func fetchNextPage(for section: BrowseSection, autoChainDepth: Int = 0) async {
        let token = videoGroups.last?.nextPageToken
        let countBefore = videoGroups.flatMap(\.videos).count
        browseLog.notice("fetchNextPage start: section=\(section.title) token=\(token?.prefix(20) ?? "nil")…")
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            // Endless feeds go on through their search once their own pages run out. Popular's
            // topic pages have no continuation of their own, so they go straight to it; Featured
            // pages through its recommendation loop while the seed pool still yields videos.
            let topicFeed: Set<BrowseSection.SectionType> = [.music, .gaming, .news, .live, .sports]
            let featuredLoop = section.type == .home && !seedPool.isEmpty
            if searchQuery != nil || topicFeed.contains(section.type) || (token == nil && !featuredLoop) {
                try await appendSearchPage(for: section, token: searchQuery != nil ? token : nil)
            } else {
                switch section.type {
                case .home:
                    // The pool is spent: recommendations are exhausted, the search takes over.
                    if await !appendFeaturedPage(), !Task.isCancelled {
                        seedPool = []
                        try await appendSearchPage(for: section, token: nil)
                    }
                case .recommended:
                    let group = try await retryWithBackoff(label: "BrowseVM[\(section.title)]") {
                        try await api.fetchHome(continuationToken: token)
                    }
                    if Task.isCancelled {
                        browseLog.notice("fetchNextPage cancelled: section=\(section.title)")
                    } else {
                        browseLog.notice(
                            "fetchNextPage success: section=\(section.title) newVideos=\(group.videos.count) nextToken=\(group.nextPageToken != nil)"
                        )
                        mergeIntoLastGroup(group)
                    }
                case .subscriptions:
                    let group = try await retryWithBackoff(label: "BrowseVM[\(section.title)]") {
                        try await api.fetchSubscriptions(continuationToken: token)
                    }
                    if Task.isCancelled {
                        browseLog.notice("fetchNextPage cancelled: section=\(section.title)")
                    } else {
                        let subs = group.videos.map {
                            "id=\($0.id),isMostRelevant=\($0.isMostRelevant)"
                        }
                        browseLog.notice(
                            "fetchNextPage success: section=\(section.title) newVideos=\(subs) nextToken=\(group.nextPageToken != nil)"
                        )
                        // Append new videos at the bottom without re-sorting. Re-sorting the
                        // already-rendered feed after every page reorders visible rows mid-scroll,
                        // which is jarring. The initial load (loadContent) sorts once before
                        // anything is on screen; subsequent pages are simply appended in the
                        // order the API returns them.
                        if videoGroups.isEmpty {
                            videoGroups.append(group)
                        } else {
                            // Use a growing set so duplicate IDs within group.videos itself
                            // (same video appearing twice in one page) are also caught.
                            let firstGroupIDs = Set(videoGroups[0].videos.map(\.id))
                            let mostRelevantIDs = Set(mostRelevantVideos.map(\.id))
                            // When hideMostRelevantSection is enabled, allow the insertion of most relevant videos
                            // when retrieved from pagination requests to preserver order, otherwise dedup as normal
                            // since they might already have been fetched in the in first page load in the most relevant shelf
                            var seenIds =
                                (settingsProvider?.hideMostRelevantSection ?? false)
                                ? firstGroupIDs.subtracting(mostRelevantIDs)
                                : firstGroupIDs
                            let newVideos = group.videos.filter { seenIds.insert($0.id).inserted }
                            videoGroups[0].videos.append(contentsOf: newVideos)
                            videoGroups[0].nextPageToken = group.nextPageToken
                        }
                    }
                case .history:
                    let group = try await retryWithBackoff(label: "BrowseVM[\(section.title)]") {
                        try await api.fetchHistory(continuationToken: token)
                    }
                    if Task.isCancelled {
                        browseLog.notice("fetchNextPage cancelled: section=\(section.title)")
                    } else {
                        browseLog.notice(
                            "fetchNextPage success: section=\(section.title) newVideos=\(group.videos.count) nextToken=\(group.nextPageToken != nil)"
                        )
                        mergeIntoLastGroup(group)
                    }
                default:
                    break
                }
            }
            // Auto-chain: when this page added nothing (e.g. it held only Shorts, which the
            // parser drops, or only videos already shown), the view's .onAppear sentinel won't
            // re-fire. Immediately fetch the next page so the feed keeps loading.
            if !Task.isCancelled, autoChainDepth < 5, hasMorePages,
                videoGroups.flatMap(\.videos).count == countBefore
            {
                browseLog.notice(
                    "fetchNextPage auto-chain (empty page): section=\(section.title) depth=\(autoChainDepth)")
                await fetchNextPage(for: section, autoChainDepth: autoChainDepth + 1)
            }
        } catch {
            if !Task.isCancelled {
                browseLog.error("fetchNextPage failed: section=\(section.title) error=\(String(describing: error))")
                self.error = error
            }
        }
    }

    /// One page of the current search; nil `token` starts the section's next search (a
    /// related one once the current search runs out). No-op when all are spent.
    private func appendSearchPage(for section: BrowseSection, token: String?) async throws {
        guard let query = token != nil ? searchQuery : takeNextSearchQuery(for: section.type) else { return }
        let group = try await retryWithBackoff(label: "BrowseVM[\(section.title)]") {
            try await api.search(query: query, continuationToken: token, filter: .default)
        }
        guard !Task.isCancelled else { return }
        browseLog.notice(
            "fetchNextPage success (search \(query)): section=\(section.title) newVideos=\(group.videos.count) nextToken=\(group.nextPageToken != nil)"
        )
        mergeIntoLastGroup(group)
    }

    /// Moves on to the section's next endless search and makes it current; nil when spent.
    private func takeNextSearchQuery(for type: BrowseSection.SectionType) -> String? {
        let queries = type.endlessSearchQueries
        guard nextSearchIndex < queries.count else { return nil }
        searchQuery = queries[nextSearchIndex]
        nextSearchIndex += 1
        return searchQuery
    }

    /// Appends `group.videos` (minus any already in the feed) to the last group, below
    /// everything shown, and takes over its pagination token. Falls back to inserting
    /// `group` as a new group if none exist yet.
    private func mergeIntoLastGroup(_ group: VideoGroup) {
        guard !videoGroups.isEmpty else {
            videoGroups.append(group)
            return
        }
        // Use a growing set so duplicate IDs within group.videos itself
        // (same video appearing twice in one page) are also caught.
        var seenIds = Set(videoGroups.flatMap(\.videos).map(\.id))
        let newVideos = group.videos.filter { seenIds.insert($0.id).inserted }
        videoGroups[videoGroups.count - 1].videos.append(contentsOf: newVideos)
        videoGroups[videoGroups.count - 1].nextPageToken = group.nextPageToken
    }

    /// Returns `videos` with duplicate IDs removed, preserving first-occurrence order.
    private func deduplicated(_ videos: [Video]) -> [Video] {
        var seen = Set<String>()
        return videos.filter { seen.insert($0.id).inserted }
    }

    // MARK: - Channel avatar enrichment

    /// Concurrently fetches the avatar thumbnail URL for each subscribed channel and
    /// patches it into `subscribedChannels` as results arrive.
    ///
    /// The TV subscription feed only returns video tiles (no channel avatars), so we
    /// fetch each channel's About tab to get the avatar URL, six requests at a time
    /// in flight. The task is cancelled automatically when the user leaves the
    /// Channels section (enrichTask?.cancel() in loadContent).
    private func enrichChannelAvatars() async {
        let snapshot = subscribedChannels
        guard !snapshot.isEmpty else { return }
        let missing = snapshot.filter { $0.thumbnailURL == nil }
        guard !missing.isEmpty else { return }
        browseLog.notice("enrichChannelAvatars: fetching avatars for \(missing.count) channels")

        let apiRef = api
        let indexByID: [String: Int] = Dictionary(
            uniqueKeysWithValues: snapshot.enumerated().map { ($1.id, $0) }
        )

        await withTaskGroup(of: (String, URL?).self) { group in
            // At most 6 About browses in flight; each finished one starts the next.
            var pending = missing.makeIterator()
            func addNext() {
                guard !Task.isCancelled, let channel = pending.next() else { return }
                let channelId = channel.id
                group.addTask {
                    let url = try? await apiRef.fetchChannelThumbnailURL(channelId: channelId)
                    return (channelId, url)
                }
            }
            for _ in 0..<6 { addNext() }
            for await (channelId, thumbURL) in group {
                addNext()
                guard !Task.isCancelled else { break }
                guard let thumbURL,
                    let idx = indexByID[channelId],
                    idx < self.subscribedChannels.count
                else { continue }
                self.subscribedChannels[idx].thumbnailURL = thumbURL
            }
        }

        let finalCount = self.subscribedChannels.filter { $0.thumbnailURL != nil }.count
        let total = self.subscribedChannels.count
        browseLog.notice("enrichChannelAvatars done: \(finalCount)/\(total) have avatars")
    }
}
