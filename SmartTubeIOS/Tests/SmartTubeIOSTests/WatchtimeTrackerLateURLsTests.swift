import Foundation
import Testing

@testable import SmartTubeIOSCore

// MARK: - WatchtimeTrackerLateURLsTests (QA-053)
//
// The AVPlayer path's first checkpoint fires on the first playing tick, seconds before the
// account-bound tracking URLs resolve. That checkpoint used to open the watch record with
// no URLs (the playback ping was skipped), so every later checkpoint sent only watchtime
// pings, which YouTube ignores: nothing reached the account's history.

private final class StatsRecordingURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var requests: [URLRequest] = []
    nonisolated(unsafe) static var body = Data()

    static func reset(body: Data = Data()) {
        lock.withLock {
            requests = []
            Self.body = body
        }
    }
    static var recorded: [URLRequest] { lock.withLock { requests } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.withLock { Self.requests.append(request) }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.lock.withLock { Self.body })
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@MainActor
@Suite("WatchtimeTracker with late tracking URLs (QA-053)", .serialized)
struct WatchtimeTrackerLateURLsTests {

    private func query(_ request: URLRequest) -> [String: String] {
        let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
    }

    @Test("a checkpoint before the URLs arrive leaves the record for the first checkpoint after")
    func recordOpensOnceURLsArrive() async throws {
        StatsRecordingURLProtocol.reset()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StatsRecordingURLProtocol.self]
        let api = InnerTubeAPI(authToken: "fake-token", session: URLSession(configuration: config))
        let tracker = WatchtimeTracker(api: api)
        let videoId = "latevid-\(UUID().uuidString.prefix(8))"
        _ = tracker.transition(to: videoId, cpn: "cpn123", flushPosition: 0, flushDuration: 0)

        // First playing tick: no URLs yet, so nothing can be sent.
        await tracker.checkpoint(position: 5, duration: 1000)
        #expect(StatsRecordingURLProtocol.recorded.isEmpty)

        let bound = URL(string: "https://s.youtube.com/api/stats/watchtime?ei=E1&vm=V1&of=O1&plid=P1")!
        tracker.setTrackingURLs(PlaybackTrackingURLs(playbackURL: bound, watchtimeURL: bound))
        await tracker.checkpoint(position: 35, duration: 1000)

        let sent = StatsRecordingURLProtocol.recorded
        #expect(sent.map { $0.url?.path } == ["/api/stats/playback", "/api/stats/watchtime"])
        let playback = query(try #require(sent.first))
        let watchtime = query(try #require(sent.last))
        #expect(sent.allSatisfy { $0.url?.host == "www.youtube.com" })
        #expect(sent.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer fake-token" })
        #expect(playback["docid"] == videoId)
        #expect(playback["cpn"] == "cpn123")
        #expect(playback["cmt"] == "0.000")
        #expect(playback["len"] == "1000.000")
        #expect(playback["ei"] == "E1" && playback["vm"] == "V1" && playback["of"] == "O1" && playback["plid"] == "P1")
        // The whole interval watched so far, not just the part after the URLs arrived.
        #expect(watchtime["st"] == "0.000")
        #expect(watchtime["et"] == "35.000")
        #expect(watchtime["cmt"] == "35.000")
        #expect(watchtime["cpn"] == "cpn123")
        #expect(watchtime["final"] == nil)
    }

    @Test("history tracking URLs come from the TV response even when its streams are ciphered")
    func tvTrackingURLsDespiteCipheredStreams() async throws {
        StatsRecordingURLProtocol.reset(
            body: Data(
                #"""
                {"playabilityStatus": {"status": "OK"},
                 "streamingData": {"adaptiveFormats": [{"itag": 137, "signatureCipher": "s=x&url=y"}]},
                 "playbackTracking": {
                   "videostatsPlaybackUrl": {"baseUrl": "https://s.youtube.com/api/stats/playback?ei=TV&vm=V&of=O"},
                   "videostatsWatchtimeUrl": {"baseUrl": "https://s.youtube.com/api/stats/watchtime?ei=TV&vm=V&of=O"}}}
                """#.utf8))
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StatsRecordingURLProtocol.self]
        let api = InnerTubeAPI(authToken: "fake-token", session: URLSession(configuration: config))

        let urls = try #require(await api.fetchHistoryTrackingURLs(videoId: "tvvid"))
        #expect(InnerTubeAPI.trackingSession(from: urls)?.eventId == "TV")
    }
}
