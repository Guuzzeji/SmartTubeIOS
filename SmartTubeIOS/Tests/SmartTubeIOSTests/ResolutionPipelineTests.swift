import Foundation
import Testing

@testable import SmartTubeIOSCore

/// ADR-0005 seam: `ResolutionPipeline` tries `StreamSource`s in order within one budget.
@Suite("ResolutionPipeline")
struct ResolutionPipelineTests {
    private struct Failed: Error {}

    private static func info(_ videoID: String) -> PlayerInfo {
        PlayerInfo(
            video: Video(id: videoID, title: "T", channelTitle: "C"), formats: [],
            hlsURL: URL(string: "https://manifest.googlevideo.com/hls"), dashURL: nil,
            captionTracks: [], trackingURLs: nil, endCards: [])
    }

    private struct Succeeding: StreamSource {
        let name: String
        func resolve(videoID: String) async throws -> PlayerInfo { ResolutionPipelineTests.info(videoID) }
    }

    private struct Throwing: StreamSource {
        let name = "throwing"
        func resolve(videoID: String) async throws -> PlayerInfo { throw Failed() }
    }

    /// Never returns until cancelled (an AsyncStream iterator ends on task cancellation).
    private struct Hanging: StreamSource {
        let name = "hanging"
        func resolve(videoID: String) async throws -> PlayerInfo {
            let (stream, continuation) = AsyncStream<Never>.makeStream()
            for await _ in stream {}
            continuation.finish()
            throw CancellationError()
        }
    }

    @Test("returns the first source that succeeds, in order")
    func firstSuccessInOrder() async {
        let pipeline = ResolutionPipeline(sources: [Succeeding(name: "a"), Succeeding(name: "b")])
        let result = await pipeline.resolve(videoID: "v1")
        #expect(result?.source == "a")
        #expect(result?.info.video.id == "v1")
    }

    @Test("skips sources that throw")
    func skipsThrowingSources() async {
        let pipeline = ResolutionPipeline(sources: [Throwing(), Succeeding(name: "b")])
        #expect(await pipeline.resolve(videoID: "v1")?.source == "b")
    }

    @Test("returns nil when every source throws")
    func allSourcesFail() async {
        let pipeline = ResolutionPipeline(sources: [Throwing(), Throwing()])
        #expect(await pipeline.resolve(videoID: "v1") == nil)
    }

    @Test("gives up when the budget expires and cancels the hanging source")
    func respectsBudget() async {
        // The injected sleep returns at once: the budget is already spent.
        let pipeline = ResolutionPipeline(
            sources: [Hanging(), Succeeding(name: "late")], sleep: { _ in })
        #expect(await pipeline.resolve(videoID: "v1") == nil)
    }

    @Test("VISIONOS is the first source the player tries")
    func visionOSFirst() {
        #expect(VisionOSHLSSource(api: InnerTubeAPI()).name == "VisionOS")
    }
}

@Suite("Cellular quality cap")
struct CellularQualityTests {
    typealias Q = AppSettings.VideoQuality

    @Test("Wi-Fi uses the preferred quality")
    func wifiUsesPreferred() {
        #expect(Q.effective(preferred: .q1080, cellular: .q480, isCostly: false) == .q1080)
        #expect(Q.effective(preferred: .auto, cellular: .q480, isCostly: false) == .auto)
    }

    @Test("a costly network caps at the lower of preferred and cellular")
    func costlyTakesLower() {
        #expect(Q.effective(preferred: .q1080, cellular: .q480, isCostly: true) == .q480)
        #expect(Q.effective(preferred: .q360, cellular: .q480, isCostly: true) == .q360)
        #expect(Q.effective(preferred: .auto, cellular: .q480, isCostly: true) == .q480)
        #expect(Q.effective(preferred: .q720, cellular: .auto, isCostly: true) == .q720)
    }

    @Test("new settings default to 480p on cellular")
    func defaultCellularQuality() {
        #expect(AppSettings().cellularQuality == .q480)
    }
}
