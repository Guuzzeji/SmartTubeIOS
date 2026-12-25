import Foundation

/// The endless recommendation loop behind Featured and the watch page's Up next: shown
/// videos seed `/next` related lists, which wait in a bounded buffer that is refilled in the
/// background from random seeds of a bounded pool of the newest shown videos. Sizes are in
/// `FeedTuning`. The owner shapes each batch (dedup, hide watched, channel cap) via `shape`.
@MainActor
public final class RecommendationLoop {
    /// Shapes `videos` against `excluding` (ids already shown or buffered); returns what to keep.
    public typealias Shape = @MainActor ([Video], _ excluding: Set<String>) async -> [Video]

    private let api: any InnerTubeAPIProtocol
    private let shape: Shape
    /// The newest shown videos, the seeds of the next recommendations (bounded).
    private var seedPool: [Video] = []
    /// Related videos fetched but not shown yet (bounded).
    private var buffer: [Video] = []
    /// The background refill in flight, if any.
    private var refillTask: Task<Void, Never>?

    public init(api: any InnerTubeAPIProtocol, shape: @escaping Shape) {
        self.api = api
        self.shape = shape
    }

    /// False once the seed pool is empty: nothing left to recommend from.
    public var hasMore: Bool { !seedPool.isEmpty }
    public var bufferedCount: Int { buffer.count }

    /// Drops everything, cancelling a refill in flight.
    public func reset() {
        refillTask?.cancel()
        refillTask = nil
        seedPool = []
        buffer = []
    }

    /// Adds shown videos to the seed pool, keeping only the newest `FeedTuning.seedPoolSize`.
    public func rememberShown(_ videos: [Video]) {
        seedPool += videos
        if seedPool.count > FeedTuning.seedPoolSize { seedPool.removeFirst(seedPool.count - FeedTuning.seedPoolSize) }
    }

    /// Shapes `videos` against `excluding` and what is already buffered, then appends them to
    /// the buffer, dropping the oldest past `FeedTuning.relatedBufferMax`.
    public func buffer(_ videos: [Video], excluding: Set<String>) async {
        let fresh = await shape(videos, excluding.union(buffer.map(\.id)))
        buffer += fresh
        if buffer.count > FeedTuning.relatedBufferMax { buffer.removeFirst(buffer.count - FeedTuning.relatedBufferMax) }
    }

    /// The next page: `FeedTuning.featuredPageSize` videos from the buffer, refilled first when
    /// it runs low. Empty when the pool has nothing left to recommend. `shownIds` are excluded
    /// from the refill. Starts a background refill afterwards if the buffer is low.
    public func nextPage(shownIds: Set<String>) async -> [Video] {
        if let refill = refillTask { await refill.value }  // a prefetch in flight is the refill
        if buffer.count < FeedTuning.featuredPageSize { await refill(excluding: shownIds) }
        guard !Task.isCancelled, !buffer.isEmpty else { return [] }
        let page = Array(buffer.prefix(FeedTuning.featuredPageSize))
        buffer.removeFirst(page.count)
        rememberShown(page)
        prefetchIfLow(excluding: shownIds.union(page.map(\.id)))
        return page
    }

    /// Starts a background refill when the buffer is below one page and none is running.
    public func prefetchIfLow(excluding shownIds: Set<String>) {
        guard buffer.count < FeedTuning.featuredPageSize, refillTask == nil else { return }
        refillTask = Task { [weak self] in
            await self?.refill(excluding: shownIds)
            self?.refillTask = nil
        }
    }

    /// Fetches related videos for `FeedTuning.seedsPerRefill` random seeds and buffers them.
    private func refill(excluding shownIds: Set<String>) async {
        let seeds = Array(seedPool.shuffled().prefix(FeedTuning.seedsPerRefill))
        guard !seeds.isEmpty else { return }
        let related = await fetchRelated(for: seeds)
        guard !Task.isCancelled else { return }
        await buffer(Self.roundRobin(seeds.map { related[$0.id] ?? [] }), excluding: shownIds)
    }

    /// `/next` for every seed concurrently; seeds that fail are left out.
    public func fetchRelated(for seeds: [Video]) async -> [String: [Video]] {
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
    public static func roundRobin(_ lists: [[Video]]) -> [Video] {
        var mixed: [Video] = []
        for index in 0..<(lists.map(\.count).max() ?? 0) {
            for list in lists where index < list.count { mixed.append(list[index]) }
        }
        return mixed
    }
}
