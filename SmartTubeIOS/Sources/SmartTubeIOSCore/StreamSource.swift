import Foundation
import os

private let pipelineLog = Logger(subsystem: appSubsystem, category: "ResolutionPipeline")

// MARK: - StreamSource (ADR-0005)

/// One way to turn a video ID into a playable `PlayerInfo`. `ResolutionPipeline` tries
/// sources in order; throwing means "not this source, try the next one".
public protocol StreamSource: Sendable {
    /// `StreamSourceID` raw value: the `ClientConfig` order/kill-switch and stats key.
    var id: String { get }
    /// Log label. Also the `tryAllStreams` label prefix, which selects the `HLSPlaybackPolicy`.
    var name: String { get }
    func resolve(videoID: String) async throws -> PlayerInfo
}

extension StreamSource {
    public var name: String { id }
}

/// The result of a successful resolution: which source won and what it returned.
public struct ResolvedStream: Sendable {
    /// The winning source's `id`.
    public let source: String
    /// The winning source's `name`.
    public let label: String
    public let info: PlayerInfo
}

// MARK: - ResolutionPipeline

/// Tries `sources` in order and returns the first success. Returns nil when every source
/// threw or `budget` ran out. `exhaustiveRetry` stays the legacy tail after this.
public struct ResolutionPipeline: Sendable {
    let sources: [any StreamSource]
    let budget: Duration
    let stats: StreamSourceStats?
    let sleep: @Sendable (Duration) async throws -> Void

    /// - Parameter stats: Receives one failure event per source that throws. The caller
    ///   records the winner's outcome once it knows whether playback started.
    /// - Parameter sleep: Waits out the budget. Injectable so tests can expire it instantly.
    public init(
        sources: [any StreamSource],
        budget: Duration = PlaybackTuning.streamResolutionBudget,
        stats: StreamSourceStats? = nil,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.sources = sources
        self.budget = budget
        self.stats = stats
        self.sleep = sleep
    }

    /// The `available` sources `config` enables, in config order with `lastWinner` first.
    public init(
        config: ClientConfig,
        lastWinner: String?,
        available: [any StreamSource],
        stats: StreamSourceStats? = nil,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        let byID = Dictionary(available.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.init(
            sources: config.orderedSourceIDs(lastWinner: lastWinner).compactMap { byID[$0] },
            budget: config.budget, stats: stats, sleep: sleep)
    }

    /// The sources after `id`, for continuing when the winner's stream didn't play.
    /// ponytail: each continuation gets a fresh budget; share a deadline if loads run long.
    public func dropping(through id: String) -> ResolutionPipeline {
        ResolutionPipeline(
            sources: Array(sources.drop { $0.id != id }.dropFirst()), budget: budget, stats: stats, sleep: sleep)
    }

    public func resolve(videoID: String) async -> ResolvedStream? {
        guard !sources.isEmpty else { return nil }
        return await withTaskGroup(of: ResolvedStream?.self) { group in
            group.addTask { [sources, stats] in
                for source in sources {
                    guard !Task.isCancelled else { return nil }
                    let start = ContinuousClock.now
                    do {
                        let info = try await source.resolve(videoID: videoID)
                        pipelineLog.notice("[pipeline] \(source.id) resolved \(videoID)")
                        return ResolvedStream(source: source.id, label: source.name, info: info)
                    } catch {
                        pipelineLog.notice("[pipeline] \(source.id) failed for \(videoID): \(error)")
                        await stats?.record(
                            source: source.id, success: false, seconds: (ContinuousClock.now - start).asSeconds)
                    }
                }
                return nil
            }
            group.addTask { [budget, sleep] in
                try? await sleep(budget)
                return nil
            }
            // First child to finish wins: a resolved stream, "all sources failed" or the budget.
            let first = await group.next() ?? nil
            group.cancelAll()
            if first == nil { pipelineLog.notice("[pipeline] no source resolved \(videoID)") }
            return first
        }
    }
}

extension Duration {
    /// Seconds as a `Double`, for stats and logs.
    public var asSeconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

// MARK: - HLSFetchSource

/// Wraps one existing `InnerTubeAPI` fetch function. Throws when the response has no HLS,
/// since only HLS plays without n/sig work.
public struct HLSFetchSource: StreamSource {
    public let id: String
    public let name: String
    let fetch: @Sendable (String) async throws -> PlayerInfo

    public init(
        id: StreamSourceID, name: String, fetch: @escaping @Sendable (_ videoID: String) async throws -> PlayerInfo
    ) {
        self.id = id.rawValue
        self.name = name
        self.fetch = fetch
    }

    public func resolve(videoID: String) async throws -> PlayerInfo {
        let info = try await fetch(videoID)
        guard info.hlsURL != nil else { throw APIError.unavailable("\(name) returned no HLS") }
        return info
    }
}

extension PlayerInfo {
    /// A bare result for sources that yield only a manifest URL (WebView HLS).
    public static func hlsOnly(video: Video, hlsURL: URL) -> PlayerInfo {
        PlayerInfo(
            video: video, formats: [], hlsURL: hlsURL, dashURL: nil, captionTracks: [], trackingURLs: nil,
            endCards: [])
    }
}

// MARK: - VisionOSHLSSource

/// yt-dlp's first-choice JS-less client: token-free HLS with H.264 up to
/// `InnerTubeClients.VisionOS.maximumHLSHeight`. Uses a fresh `VideoPreloadCache`
/// prefetch when one exists. Throws when the response has no HLS.
public struct VisionOSHLSSource: StreamSource {
    let api: InnerTubeAPI

    public init(api: InnerTubeAPI) { self.api = api }

    public var id: String { StreamSourceID.visionOS.rawValue }
    public var name: String { "VisionOS" }

    public func resolve(videoID: String) async throws -> PlayerInfo {
        if let prefetched = await VideoPreloadCache.shared.takePrefetchedStream(for: videoID) {
            pipelineLog.notice("[pipeline] visionos using prefetched stream for \(videoID)")
            return prefetched
        }
        let info = try await api.fetchPlayerInfoVisionOS(videoId: videoID)
        guard info.hlsURL != nil else { throw APIError.unavailable("VisionOS returned no HLS") }
        return info
    }
}

// MARK: - StreamSourceStats

/// On-device ring buffer of the last `capacity` source outcomes, for adaptive ordering
/// and Settings › Playback diagnostics.
public actor StreamSourceStats: UserDefaultsBackedStore {
    public struct Event: Codable, Sendable, Equatable {
        public let source: String
        public let success: Bool
        public let seconds: Double
    }

    public struct Summary: Sendable, Identifiable, Equatable {
        public let id: String
        public let attempts: Int
        public let successRate: Double
        public let averageSeconds: Double
    }

    public static let shared = StreamSourceStats()
    static let defaultsKey = "streamSourceStats.events"
    static let capacity = 50

    let defaults: UserDefaults
    private var events: [Event]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        events = Self.loadFrom(defaults) ?? []
    }

    public func record(source: String, success: Bool, seconds: Double) {
        pipelineLog.notice(
            "[stats] \(source, privacy: .public) success=\(success) seconds=\(seconds, format: .fixed(precision: 2))")
        events.append(Event(source: source, success: success, seconds: seconds))
        if events.count > Self.capacity { events.removeFirst(events.count - Self.capacity) }
        persist()
    }

    /// The source that most recently played a video.
    public var lastWinner: String? { events.last(where: \.success)?.source }

    public var allEvents: [Event] { events }

    /// Per-source success rate and mean time, most-attempted first.
    public func summaries() -> [Summary] {
        // Explicit steps: Xcode 26 cannot type-check this as one chained expression.
        let groups: [String: [Event]] = Dictionary(grouping: events, by: \.source)
        let summaries: [Summary] = groups.map { source, events in
            let attempts = Double(events.count)
            let successes = Double(events.filter(\.success).count)
            let totalSeconds: Double = events.reduce(0) { $0 + $1.seconds }
            return Summary(
                id: source, attempts: events.count,
                successRate: successes / attempts, averageSeconds: totalSeconds / attempts)
        }
        return summaries.sorted { ($0.attempts, $1.id) > ($1.attempts, $0.id) }
    }

    func encodedValue() -> [Event] { events }
}
