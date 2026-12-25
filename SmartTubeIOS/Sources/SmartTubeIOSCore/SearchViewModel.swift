import Foundation
import Observation

// MARK: - SearchViewModel
//
// Mirrors the Android `SearchPresenter`.

@MainActor
@Observable
public final class SearchViewModel {

    /// Editing the query leaves the submitted state (the view shows suggestions);
    /// emptying it (clear button, backspace, tab re-tap) also drops the results so the
    /// idle Browse/Recent view returns.
    public var query: String = "" {
        didSet {
            guard query != oldValue else { return }
            if query.isEmpty { clearResults() } else { hasSubmitted = false }
        }
    }
    public var filter: SearchFilter = .default
    public private(set) var results: [Video] = []
    public private(set) var suggestions: [String] = []
    public private(set) var history: [SearchHistoryEntry] = []
    public private(set) var isLoading: Bool = false
    public var error: Error?
    /// A search ran for the current query; false again once the query is edited.
    public private(set) var hasSubmitted = false

    private let api: any InnerTubeAPIProtocol
    private let historyStore: SearchHistoryStore
    private var nextPageToken: String?
    private var searchTask: Task<Void, Never>?
    private var suggestTask: Task<Void, Never>?
    private var hideObserverTasks: [Task<Void, Never>] = []

    /// History entries that match the current query (case-insensitive). Returns
    /// the full history when the query is empty.
    public var filteredHistory: [SearchHistoryEntry] {
        guard !query.isEmpty else { return history }
        return history.filter { $0.query.localizedCaseInsensitiveContains(query) }
    }

    public init(api: any InnerTubeAPIProtocol = InnerTubeAPI(), historyStore: SearchHistoryStore = .shared) {
        self.api = api
        self.historyStore = historyStore
        Task { await loadHistory() }
        observeFeedHideNotifications()
    }

    /// Call from `.task(id: query)` in the view to debounce live suggestions.
    /// When `q` is empty, clears the suggestions immediately.
    public func updateSuggestions(for q: String) async {
        if q.isEmpty {
            suggestions = []
            return
        }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        fetchSuggestions(for: q)
    }

    public func search() {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        hasSubmitted = true
        results = []
        error = nil
        nextPageToken = nil
        searchTask?.cancel()
        searchTask = Task { await performSearch(query: trimmed, filter: filter) }
        Task { await recordSearch(trimmed) }
    }

    private func clearResults() {
        searchTask?.cancel()
        hasSubmitted = false
        results = []
        error = nil
        nextPageToken = nil
        isLoading = false
    }

    // MARK: - History management

    /// Loads history from the store into the published `history` property.
    public func loadHistory() async {
        history = await historyStore.all
    }

    /// Saves `query` to history and refreshes the in-memory list.
    private func recordSearch(_ query: String) async {
        await historyStore.add(query)
        history = await historyStore.all
    }

    /// Removes a single entry from history.
    public func removeHistoryEntry(_ query: String) {
        Task {
            await historyStore.remove(query)
            history = await historyStore.all
        }
    }

    /// Clears all history entries.
    public func clearHistory() {
        Task {
            await historyStore.clear()
            history = await historyStore.all
        }
    }

    /// Apply a new filter and re-run the current search immediately.
    public func applyFilter(_ newFilter: SearchFilter) {
        filter = newFilter
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        hasSubmitted = true
        results = []
        error = nil
        nextPageToken = nil
        searchTask?.cancel()
        searchTask = Task { await performSearch(query: query, filter: filter) }
    }

    public func loadMore() {
        guard let token = nextPageToken, !isLoading else { return }
        error = nil
        searchTask = Task { await performSearch(query: query, continuationToken: token, filter: filter) }
    }

    private func performSearch(query: String, continuationToken: String? = nil, filter: SearchFilter = .default) async {
        isLoading = true
        // A cancelled fetch was replaced; the newer one owns isLoading (QA-063, QA-065).
        defer { if !Task.isCancelled { isLoading = false } }
        do {
            let group = try await retryWithBackoff(label: "SearchVM") {
                try await api.search(query: query, continuationToken: continuationToken, filter: filter)
            }
            guard !Task.isCancelled else { return }
            if continuationToken == nil {
                results = group.videos
            } else {
                results.append(contentsOf: group.videos)
            }
            nextPageToken = group.nextPageToken
        } catch {
            if !Task.isCancelled { self.error = error }
        }
    }

    private func fetchSuggestions(for query: String) {
        suggestTask?.cancel()
        suggestTask = Task {
            do {
                let s = try await api.fetchSearchSuggestions(query: query)
                guard !Task.isCancelled else { return }
                suggestions = s
            } catch {
                if !Task.isCancelled { suggestions = [] }
            }
        }
    }

    // MARK: - Feed hide handling

    private func observeFeedHideNotifications() {
        hideObserverTasks.append(
            Task { [weak self] in
                for await note in NotificationCenter.default.notifications(named: .hideVideoFromFeed) {
                    guard let self else { return }
                    guard let videoId = note.userInfo?["videoId"] as? String else { continue }
                    self.results.removeAll { $0.id == videoId }
                }
            })
        hideObserverTasks.append(
            Task { [weak self] in
                for await note in NotificationCenter.default.notifications(named: .hideChannelFromFeed) {
                    guard let self else { return }
                    guard let channelId = note.userInfo?["channelId"] as? String else { continue }
                    self.results.removeAll { $0.channelId == channelId }
                }
            })
    }
}

// MARK: - ChannelViewModel

@MainActor
@Observable
public final class ChannelViewModel {

    public private(set) var channel: Channel?
    /// The channel's Videos tab, newest first. This is the only list that pages.
    public private(set) var videos: [Video] = []
    /// The Playlists tab; loaded on first request.
    public private(set) var playlists: [PlaylistInfo]?
    /// The last Playlists load failed; `playlists` stays `nil` so the next call retries.
    public private(set) var playlistsError: Error?
    public private(set) var isLoading: Bool = false
    public var error: Error?

    private let api: any InnerTubeAPIProtocol
    private var nextPageToken: String?
    private var hideObserverTasks: [Task<Void, Never>] = []

    public init(api: any InnerTubeAPIProtocol = InnerTubeAPI()) {
        self.api = api
        observeFeedHideNotifications()
    }

    public func load(channelId: String) {
        Task { await loadAsync(channelId: channelId) }
    }

    func loadAsync(channelId: String) async {
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            // The Home tab's continuation tokens are per shelf and return no videos, so paging
            // them stopped the list after the first page (#138). Page the Videos tab instead,
            // and keep Home for the header. A UC… id is final, so its Videos tab loads
            // alongside the header; a handle resolves through the header first.
            let isFinalId = channelId.hasPrefix("UC")
            async let earlyGrid = isFinalId ? videosTab(channelId) : nil
            let (ch, home) = try await api.fetchChannel(channelId: channelId)
            channel = ch
            let grid = isFinalId ? await earlyGrid : await videosTab(ch.id)
            if let grid, !grid.videos.isEmpty {
                videos = grid.videos
                nextPageToken = grid.nextPageToken
            } else {
                // No Videos tab (or the request failed): show what Home has, as before.
                videos = home.videos
                nextPageToken = home.nextPageToken
            }
        } catch {
            self.error = error
        }
    }

    private func videosTab(_ channelId: String) async -> VideoGroup? {
        try? await retryWithBackoff(label: "ChannelVM") {
            try await api.fetchChannelVideos(channelId: channelId, continuationToken: nil)
        }
    }

    public func loadMore() {
        Task { await loadMoreAsync() }
    }

    /// Fetches the Playlists tab once it succeeds.
    public func loadPlaylists() async {
        guard playlists == nil, let id = channel?.id else { return }
        playlistsError = nil
        do {
            playlists = try await api.fetchChannelPlaylists(channelId: id)
        } catch {
            playlistsError = error
        }
    }

    func loadMoreAsync() async {
        guard let id = channel?.id, let token = nextPageToken, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let group = try await retryWithBackoff(label: "ChannelVM") {
                try await api.fetchChannelVideos(channelId: id, continuationToken: token)
            }
            videos.append(contentsOf: group.videos)
            nextPageToken = group.nextPageToken
        } catch {
            self.error = error
        }
    }

    // MARK: - Feed hide handling

    private func observeFeedHideNotifications() {
        hideObserverTasks.append(
            Task { [weak self] in
                for await note in NotificationCenter.default.notifications(named: .hideVideoFromFeed) {
                    guard let self else { return }
                    guard let videoId = note.userInfo?["videoId"] as? String else { continue }
                    self.videos.removeAll { $0.id == videoId }
                }
            })
        hideObserverTasks.append(
            Task { [weak self] in
                for await note in NotificationCenter.default.notifications(named: .hideChannelFromFeed) {
                    guard let self else { return }
                    guard let channelId = note.userInfo?["channelId"] as? String else { continue }
                    self.videos.removeAll { $0.channelId == channelId }
                }
            })
    }
}
