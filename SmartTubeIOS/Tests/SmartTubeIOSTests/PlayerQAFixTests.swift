import Foundation
import Testing

@testable import SmartTubeIOS
@testable import SmartTubeIOSCore

/// Never answers; reports each request start so the test cancels a load mid-flight.
/// Cancelling the URLSession task then throws URLError.cancelled (-999), not CancellationError.
private final class HangingURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var onStart: (@Sendable () -> Void)?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { Self.onStart?() }
    override func stopLoading() {}
}

@Suite("Cancelled load surfaces no error (QA-037)", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct LoadCancellationTests {
    @Test("suspend() during an in-flight load leaves no error banner")
    func suspendDuringLoadSetsNoError() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HangingURLProtocol.self]
        let vm = PlaybackViewModel(api: InnerTubeAPI(authToken: nil, session: URLSession(configuration: config)))
        let (started, startedContinuation) = AsyncStream<Void>.makeStream()
        HangingURLProtocol.onStart = { startedContinuation.yield() }
        defer { HangingURLProtocol.onStart = nil }

        vm.load(video: Video(id: "qa037cancel", title: "qa037cancel", channelTitle: ""))
        let task = vm.loadTask
        for await _ in started { break }
        vm.suspend()
        await task?.value

        #expect(vm.error == nil)
        #expect(vm.isLoading == false)
    }
}

@Suite("Background play off pauses for good (QA-039)")
@MainActor
struct BackgroundPlayOffTests {
    @Test("handleBackground() clears isPlaying so the rate observer cannot treat the pause as a stall")
    func handleBackgroundClearsIsPlaying() {
        var settings = AppSettings()
        settings.backgroundPlaybackEnabled = false
        let vm = PlaybackViewModel(settings: settings)
        vm.isPlaying = true
        vm.handleBackground()
        #expect(vm.isPlaying == false)
    }

    @Test("Background play on keeps playing")
    func handleBackgroundKeepsPlayingWhenEnabled() {
        let vm = PlaybackViewModel()
        vm.isPlaying = true
        vm.handleBackground()
        #expect(vm.isPlaying == true)
    }
}
