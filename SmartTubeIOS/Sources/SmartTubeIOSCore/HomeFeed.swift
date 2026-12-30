import Foundation

/// Signed-in Featured: every video comes from the account's YouTube home. Loads the
/// "Recommended" shelf to its end, then the first videos of the other shelves, then more of
/// each shelf, and spreads them with `FeedOrder`. The feed is finite. One instance per load.
@MainActor
final class HomeFeed {
    /// Drops videos already in `excluding` and any the user hides; returns what to keep.
    typealias Shape = @MainActor ([Video], _ excluding: Set<String>) async -> [Video]

    /// Requests are made with `hl: en`, so the title is stable. Without this shelf the others
    /// are used in YouTube's order.
    private static let recommendedTitle = "Recommended"

    private let api: any InnerTubeAPIProtocol
    private let embedTitles: EmbedTitles?
    private let shape: Shape

    private var hasStarted = false
    private var requestCount = 0
    private var recommendedToken: String?
    private var pageToken: String?
    /// First videos of the other shelves, waiting for "Recommended" to run out.
    private var firstVideos: [Video] = []
    /// Tokens for more of each other shelf, used in turn.
    private var shelfTokens: [String] = []

    private var seen: Set<String> = []
    /// Videos queued so far: the next one's place in YouTube's order.
    private var placeCount = 0
    private var pending: [FeedOrder.Candidate] = []
    private var shown: [FeedOrder.Candidate] = []
    private var prefetchTask: Task<Void, Never>?

    init(api: any InnerTubeAPIProtocol, embedTitles: EmbedTitles?, shape: @escaping Shape) {
        self.api = api
        self.embedTitles = embedTitles
        self.shape = shape
    }

    deinit { prefetchTask?.cancel() }

    var hasMore: Bool { !pending.isEmpty || canLoad }

    private var canLoad: Bool {
        guard requestCount < FeedTuning.maxHomeRequests else { return !firstVideos.isEmpty }
        return !hasStarted || recommendedToken != nil || !firstVideos.isEmpty || pageToken != nil
            || !shelfTokens.isEmpty
    }

    /// The next page in its final order; empty once the feed has ended. Throws only when there
    /// is nothing left to show, so a failed request surfaces after the loaded videos are used.
    func nextPage() async throws -> [Video] {
        await prefetchTask?.value
        prefetchTask = nil
        do {
            // The first page shows early, chosen from fewer videos than the later ones.
            try await fill(to: shown.isEmpty ? FeedTuning.firstPagePool : FeedTuning.pagePool)
        } catch {
            if pending.isEmpty { throw error }
        }
        try Task.checkCancellation()
        let page = FeedOrder.take(FeedTuning.featuredPageSize, from: &pending, shown: &shown)
        if canLoad {
            prefetchTask = Task { [weak self] in try? await self?.fill(to: FeedTuning.pagePool) }
        }
        return page
    }

    /// Waits for the background load. Lets tests await instead of sleeping.
    func awaitPrefetch() async { await prefetchTask?.value }

    private func fill(to size: Int) async throws {
        while pending.count < size, canLoad {
            try Task.checkCancellation()
            try await loadNext()
        }
    }

    /// One step through the sources in order. A failed step keeps its token for the next try.
    private func loadNext() async throws {
        if !hasStarted {
            let page = try await fetchShelves(nil)
            hasStarted = true
            await add(page)
        } else if let token = recommendedToken {
            requestCount += 1
            let group = try await api.fetchHome(continuationToken: token)
            recommendedToken = group.nextPageToken
            await add(group.videos)
        } else if !firstVideos.isEmpty {
            let videos = firstVideos
            firstVideos = []
            await add(videos)
        } else if let token = pageToken {
            await add(try await fetchShelves(token))
        } else {
            try await loadMoreOfShelves()
        }
    }

    private func fetchShelves(_ token: String?) async throws -> HomeShelves {
        requestCount += 1
        return try await api.fetchHomeShelves(continuationToken: token)
    }

    private func add(_ page: HomeShelves) async {
        pageToken = page.nextPageToken
        for shelf in page.shelves {
            if shelf.title == Self.recommendedTitle {
                recommendedToken = shelf.nextPageToken
                await add(shelf.videos)
            } else {
                firstVideos += shelf.videos
                if let token = shelf.nextPageToken { shelfTokens.append(token) }
            }
        }
    }

    /// The next page of a few shelves at once, one video from each in turn. Whole shelves often
    /// share a topic, so loading them one by one would leave `FeedOrder` nothing to mix.
    private func loadMoreOfShelves() async throws {
        let tokens = Array(shelfTokens.prefix(FeedTuning.shelvesPerLoad))
        requestCount += tokens.count
        let api = api
        let results = await withTaskGroup(of: (Int, Result<VideoGroup, any Error>).self) { group in
            for (index, token) in tokens.enumerated() {
                group.addTask {
                    do { return (index, .success(try await api.fetchHome(continuationToken: token))) } catch {
                        return (index, .failure(error))
                    }
                }
            }
            var results: [Int: Result<VideoGroup, any Error>] = [:]
            for await (index, result) in group { results[index] = result }
            return results
        }
        var lists: [[Video]] = []
        var next: [String] = []
        var failure: (any Error)?
        for (index, token) in tokens.enumerated() {
            switch results[index] {
            case .success(let group):
                lists.append(group.videos)
                if let more = group.nextPageToken { next.append(more) }
            case .failure(let error):
                failure = error
                next.append(token)
            case nil: break
            }
        }
        if lists.isEmpty, let failure { throw failure }
        shelfTokens = Array(shelfTokens.dropFirst(tokens.count)) + next
        await add(RecommendationLoop.roundRobin(lists))
    }

    private func add(_ videos: [Video]) async {
        let kept = await shape(videos, seen)
        seen.formUnion(videos.map(\.id))
        guard !kept.isEmpty else { return }
        let vectors = await embedTitles?(kept.map(\.title)) ?? []
        let firstPlace = placeCount
        placeCount += kept.count
        pending += kept.enumerated().map { index, video in
            FeedOrder.Candidate(
                video: video, place: firstPlace + index, vector: index < vectors.count ? vectors[index] : nil)
        }
    }
}

/// Title vectors for `FeedOrder`, in order; nil for a title that cannot be compared this way.
/// Passed in because Core is Foundation-only.
public typealias EmbedTitles = @Sendable ([String]) async -> [[Double]?]
