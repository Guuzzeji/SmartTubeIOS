import Foundation
import Synchronization
import Testing

@testable import SmartTubeIOSCore

/// Counts requests per URL path and answers every one with `body`.
private final class CountingURLProtocol: URLProtocol, @unchecked Sendable {
    static let counts = Mutex<[String: Int]>([:])
    nonisolated(unsafe) static var body = Data()

    static func count(_ path: String) -> Int { counts.withLock { $0[path] ?? 0 } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let path = request.url?.path ?? ""
        Self.counts.withLock { $0[path, default: 0] += 1 }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("Watch open request dedupe (PERF-AUDIT #2, STS)", .serialized)
struct WatchOpenRequestDedupeTests {
    init() {
        CountingURLProtocol.counts.withLock { $0 = [:] }
        CountingURLProtocol.body = Data(#"{"VISITOR_DATA":"vd-seeded","STS":20123}"#.utf8)
    }

    private func makeAPI() -> InnerTubeAPI {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CountingURLProtocol.self]
        return InnerTubeAPI(authToken: nil, session: URLSession(configuration: config))
    }

    @Test("a recent VisionOS seed is reused instead of downloading the watch page again")
    func visionOSSeedReused() async {
        let api = makeAPI()
        await api.seedVisionOSSession(videoId: "a")
        await api.seedVisionOSSession(videoId: "b")
        #expect(CountingURLProtocol.count("/watch") == 1)
        #expect(await api.currentVisitorData() == "vd-seeded")
    }

    @Test("concurrent VisionOS seeds share one watch-page request")
    func visionOSSeedJoinsInFlight() async {
        let api = makeAPI()
        async let first: Void = api.seedVisionOSSession(videoId: "a")
        async let second: Void = api.seedVisionOSSession(videoId: "b")
        _ = await (first, second)
        #expect(CountingURLProtocol.count("/watch") == 1)
    }

    @Test("clearing visitorData (network change) forces a fresh seed")
    func visionOSReseedsAfterVisitorDataReset() async {
        let api = makeAPI()
        await api.seedVisionOSSession(videoId: "a")
        await api.resetVisitorData()
        await api.seedVisionOSSession(videoId: "a")
        #expect(CountingURLProtocol.count("/watch") == 2)
    }

    @Test("concurrent signatureTimestamp lookups share one homepage request")
    func signatureTimestampJoinsInFlight() async {
        let api = makeAPI()
        async let first = api.fetchSignatureTimestampIfNeeded()
        async let second = api.fetchSignatureTimestampIfNeeded()
        let results = await [first, second]
        #expect(results == [20123, 20123])
        #expect(CountingURLProtocol.count("/") == 1)
    }
}
