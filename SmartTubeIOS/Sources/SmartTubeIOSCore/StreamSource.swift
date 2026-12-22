import Foundation
import os

private let pipelineLog = Logger(subsystem: appSubsystem, category: "ResolutionPipeline")

// MARK: - StreamSource (ADR-0005)

/// One way to turn a video ID into a playable `PlayerInfo`. `ResolutionPipeline` tries
/// sources in order; throwing means "not this source, try the next one".
public protocol StreamSource: Sendable {
    /// Log label. Also the `tryAllStreams` label prefix, which selects the `HLSPlaybackPolicy`.
    var name: String { get }
    func resolve(videoID: String) async throws -> PlayerInfo
}

/// The result of a successful resolution: which source won and what it returned.
public struct ResolvedStream: Sendable {
    public let source: String
    public let info: PlayerInfo
}

// MARK: - ResolutionPipeline

/// Tries `sources` in order and returns the first success. Returns nil when every source
/// threw or `budget` ran out. `exhaustiveRetry` stays the legacy tail after this.
public struct ResolutionPipeline: Sendable {
    let sources: [any StreamSource]
    let budget: Duration
    let sleep: @Sendable (Duration) async throws -> Void

    /// - Parameter sleep: Waits out the budget. Injectable so tests can expire it instantly.
    public init(
        sources: [any StreamSource],
        budget: Duration = PlaybackTuning.streamResolutionBudget,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.sources = sources
        self.budget = budget
        self.sleep = sleep
    }

    public func resolve(videoID: String) async -> ResolvedStream? {
        await withTaskGroup(of: ResolvedStream?.self) { group in
            group.addTask {
                for source in sources {
                    guard !Task.isCancelled else { return nil }
                    do {
                        let info = try await source.resolve(videoID: videoID)
                        pipelineLog.notice("[pipeline] \(source.name) resolved \(videoID)")
                        return ResolvedStream(source: source.name, info: info)
                    } catch {
                        pipelineLog.notice("[pipeline] \(source.name) failed for \(videoID): \(error)")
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

// MARK: - VisionOSHLSSource

/// yt-dlp's first-choice JS-less client: token-free HLS with H.264 up to
/// `InnerTubeClients.VisionOS.maximumHLSHeight`. Throws when the response has no HLS.
public struct VisionOSHLSSource: StreamSource {
    let api: InnerTubeAPI

    public init(api: InnerTubeAPI) { self.api = api }

    public var name: String { "VisionOS" }

    public func resolve(videoID: String) async throws -> PlayerInfo {
        let info = try await api.fetchPlayerInfoVisionOS(videoId: videoID)
        guard info.hlsURL != nil else { throw APIError.unavailable("VisionOS returned no HLS") }
        return info
    }
}
