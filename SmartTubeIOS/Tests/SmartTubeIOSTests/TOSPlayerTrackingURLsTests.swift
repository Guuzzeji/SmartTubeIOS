import Foundation
import Testing

@testable import SmartTubeIOS
@testable import SmartTubeIOSCore

// MARK: - TOSPlayerTrackingURLsTests (QA-090)
//
// The TOS player took cached tracking URLs when present. Those usually come from the
// signed-out prefetch, so a signed-in TOS video sent signed-out pings.

private final class TOSTrackingURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var requests: [URLRequest] = []

    static func reset() { lock.withLock { requests = [] } }
    static var recorded: [URLRequest] { lock.withLock { requests } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.withLock { Self.requests.append(request) }
        let body = Data(
            #"""
            {"playbackTracking": {
               "videostatsPlaybackUrl": {"baseUrl": "https://s.youtube.com/api/stats/playback?ei=ACCOUNT&vm=V&of=O"},
               "videostatsWatchtimeUrl": {"baseUrl": "https://s.youtube.com/api/stats/watchtime?ei=ACCOUNT&vm=V&of=O"}}}
            """#.utf8)
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@MainActor
@Suite("TOS player tracking URLs (QA-090)", .serialized)
struct TOSPlayerTrackingURLsTests {
    private let cachedURLs: PlaybackTrackingURLs = {
        let url = URL(string: "https://s.youtube.com/api/stats/playback?ei=CACHED&vm=V&of=O")!
        return PlaybackTrackingURLs(playbackURL: url, watchtimeURL: url)
    }()

    /// The `ei` of the playback ping the first checkpoint sends.
    private func pingEventId(signedIn: Bool) async throws -> String? {
        TOSTrackingURLProtocol.reset()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TOSTrackingURLProtocol.self]
        let api = InnerTubeAPI(authToken: signedIn ? "fake-token" : nil, session: URLSession(configuration: config))
        let vm = TOSPlayerViewModel(videoId: "tosvid-\(UUID().uuidString.prefix(8))", api: api)
        vm.hasAuthToken = signedIn
        _ = vm.tracker.transition(to: vm.videoId, cpn: "cpn", flushPosition: 0, flushDuration: 0)

        await vm.resolveTrackingURLs(cached: cachedURLs)
        await vm.tracker.checkpoint(position: 35, duration: 1000)

        let ping = try #require(TOSTrackingURLProtocol.recorded.first { $0.url?.path == "/api/stats/playback" })
        return URLComponents(url: ping.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "ei" }?
            .value
    }

    @Test("signed in, account-bound URLs win over cached ones")
    func signedInFetchesAccountURLs() async throws {
        #expect(try await pingEventId(signedIn: true) == "ACCOUNT")
    }

    @Test("signed out, the cached URLs are used without a /player request")
    func signedOutUsesCache() async throws {
        #expect(try await pingEventId(signedIn: false) == "CACHED")
        #expect(!TOSTrackingURLProtocol.recorded.contains { $0.url?.path.hasSuffix("/player") == true })
    }
}
