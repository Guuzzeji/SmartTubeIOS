import Foundation
import Testing

@testable import SmartTubeIOSCore

// MARK: - FixerPerfFeedsTests
//
// PERF-AUDIT Top-10 #4 (token refresh reloads), keep-content refresh, #6 (prefetch gating),
// #9 (signed-out Featured, topic-channel memo).

@Suite("Perf: feed reloads")
@MainActor
struct FeedReloadTests {

    private func homeVM(_ mock: MockInnerTubeAPI) -> BrowseViewModel {
        BrowseViewModel(api: mock, initialSection: BrowseSection(type: .home))
    }

    @Test("A refreshed token for the same session does not reload or wipe the feed")
    func tokenRefreshKeepsFeed() async {
        let mock = MockInnerTubeAPI()
        mock.homeShelvesResult = HomeShelves(shelves: [
            VideoGroup(title: "Rec", videos: [Video(id: "home_000001", title: "", channelTitle: "")])
        ])
        let vm = homeVM(mock)
        await vm.updateAuthToken("token-1")  // signing in loads
        await vm.awaitFetch()
        #expect(mock.calls.filter { $0.method == "fetchHomeShelves" }.count == 1)

        await vm.updateAuthToken("token-2")  // hourly refresh
        #expect(!vm.isLoading)
        #expect(vm.videoGroups.flattenedUniqueVideos.map(\.id) == ["home_000001"])
        #expect(mock.calls.filter { $0.method == "fetchHomeShelves" }.count == 1)
        #expect(mock.calls.last == .init(method: "setAuthToken", args: ["token-2"]))
    }

    @Test("Signing in from signed out reloads")
    func signInReloads() async {
        let mock = MockInnerTubeAPI()
        let vm = homeVM(mock)
        await vm.updateAuthToken(nil)
        #expect(!vm.isLoading)
        await vm.updateAuthToken("token-1")
        #expect(vm.isLoading)
        await vm.awaitFetch()
        #expect(mock.calls.contains { $0.method == "fetchHomeShelves" })
    }

    @Test("keepContent refresh shows the old feed until the new response replaces it")
    func keepContentRefresh() async {
        let mock = MockInnerTubeAPI()
        mock.musicResult = VideoGroup(title: "Music", videos: [Video(id: "music_old01", title: "", channelTitle: "")])
        let vm = BrowseViewModel(api: mock, initialSection: BrowseSection(type: .music))
        vm.loadContent(source: "test")
        await vm.awaitFetch()

        mock.musicResult = VideoGroup(title: "Music", videos: [Video(id: "music_new01", title: "", channelTitle: "")])
        vm.loadContent(refresh: true, keepContent: true, source: "test")
        #expect(vm.isLoading)
        #expect(vm.videoGroups.flattenedUniqueVideos.map(\.id) == ["music_old01"])
        await vm.awaitFetch()
        #expect(vm.videoGroups.flattenedUniqueVideos.map(\.id) == ["music_new01"])
    }

    @Test("A plain refresh still clears the feed first")
    func plainRefreshClears() async {
        let mock = MockInnerTubeAPI()
        mock.musicResult = VideoGroup(title: "Music", videos: [Video(id: "music_old01", title: "", channelTitle: "")])
        let vm = BrowseViewModel(api: mock, initialSection: BrowseSection(type: .music))
        vm.loadContent(source: "test")
        await vm.awaitFetch()
        vm.loadContent(refresh: true, source: "test")
        #expect(vm.videoGroups.isEmpty)
        await vm.awaitFetch()
    }

    @Test("No pagination while a refresh is in flight")
    func noLoadMoreDuringRefresh() async {
        let mock = MockInnerTubeAPI()
        let first = Video(id: "rec_AAAAAAA", title: "", channelTitle: "")
        mock.homeResult = VideoGroup(title: "Rec", videos: [first], nextPageToken: "page2")
        let vm = BrowseViewModel(api: mock, initialSection: BrowseSection(type: .recommended))
        vm.loadContent(source: "test")
        await vm.awaitFetch()
        vm.loadContent(refresh: true, keepContent: true, source: "test")
        let refreshCalls = mock.calls.count
        vm.loadMoreIfNeeded(lastVideo: first)
        await vm.awaitFetch()
        #expect(!mock.calls.dropFirst(refreshCalls).contains { $0.method == "fetchHome" && $0.args == ["page2"] })
    }

    @Test("refreshIfStale leaves a never-loaded feed to its view's first load")
    func refreshIfStaleSkipsNeverLoaded() {
        let vm = BrowseViewModel(api: MockInnerTubeAPI(), initialSection: BrowseSection(type: .music))
        vm.refreshIfStale(threshold: 0)
        #expect(!vm.isLoading)
    }

    @Test("Signed in, token refresh failed: Featured loads once instead of waiting")
    func tokenRefreshFailureLoadsOnce() async {
        let mock = MockInnerTubeAPI()
        mock.musicResult = VideoGroup(title: "Music", videos: [Video(id: "music_00001", title: "", channelTitle: "")])
        let vm = homeVM(mock)
        await vm.updateAuthToken(nil)  // signed in, expired token cleared at launch
        #expect(!vm.isLoading)
        vm.authTokenUnavailable()  // the launch refresh completed without a token
        #expect(vm.isLoading)
        await vm.awaitFetch()
        vm.authTokenUnavailable()  // repeated failures do not reload
        #expect(!vm.isLoading)
        #expect(mock.calls.filter { $0.method == "fetchMusic" }.count == 1)
        #expect(vm.videoGroups.first?.videos.first?.id == "music_00001")
    }

    @Test("Signing out replaces the personal Home with the signed-out feed")
    func signOutReloadsHome() async {
        let mock = MockInnerTubeAPI()
        mock.homeShelvesResult = HomeShelves(shelves: [
            VideoGroup(title: "Rec", videos: [Video(id: "home_000001", title: "", channelTitle: "")])
        ])
        mock.musicResult = VideoGroup(title: "Music", videos: [Video(id: "music_00001", title: "", channelTitle: "")])
        let vm = homeVM(mock)
        await vm.updateAuthToken("token-1")
        await vm.awaitFetch()
        #expect(vm.videoGroups.flattenedUniqueVideos.map(\.id) == ["home_000001"])
        await vm.updateAuthToken(nil)
        #expect(vm.videoGroups.isEmpty)
        await vm.awaitFetch()
        #expect(vm.isAuthRequired)
        #expect(vm.videoGroups.flattenedUniqueVideos.map(\.id) == ["music_00001"])
    }

    @Test("Signed-out Featured skips the home browse")
    func signedOutFeaturedSkipsHomeRows() async {
        let mock = MockInnerTubeAPI()
        mock.musicResult = VideoGroup(title: "Music", videos: [Video(id: "music_00001", title: "", channelTitle: "")])
        let vm = homeVM(mock)
        vm.loadContent(source: "test")
        await vm.awaitFetch()
        #expect(!mock.calls.contains { $0.method == "fetchHomeShelves" })
        #expect(vm.isAuthRequired)
        #expect(vm.videoGroups.first?.videos.first?.id == "music_00001")
    }
}

// MARK: - Prefetch gating

/// Counts requests per host; every request gets an empty 200.
private final class CountingURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var urls: [String] = []
    nonisolated(unsafe) static var body = Data("{}".utf8)
    private static let lock = NSLock()

    static func reset(body: Data = Data("{}".utf8)) {
        lock.withLock {
            urls = []
            self.body = body
        }
    }

    static func count(_ needle: String) -> Int { lock.withLock { urls.filter { $0.contains(needle) }.count } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let body = Self.lock.withLock {
            Self.urls.append(request.url?.absoluteString ?? "")
            return Self.body
        }
        let response = HTTPURLResponse(
            url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private func stubSession() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [CountingURLProtocol.self]
    return URLSession(configuration: config)
}

@Suite("Perf: prefetch and topic memo", .serialized)
struct PrefetchGatingTests {

    @Test("Prefetch with SponsorBlock off and DeArrow off calls neither service")
    func prefetchGatedOnSettings() async {
        CountingURLProtocol.reset()
        let session = stubSession()
        let cache = VideoPreloadCache(
            api: InnerTubeAPI(authToken: nil, session: session),
            sponsorBlock: SponsorBlockService(session: session),
            deArrow: DeArrowService(session: session))
        await cache.prefetch(videoId: "gateVid0001", sponsorCategories: [], deArrow: false, authToken: nil)
        await cache.awaitPrefetch(videoId: "gateVid0001")
        #expect(CountingURLProtocol.count("skipSegments") == 0)
        #expect(CountingURLProtocol.count("branding") == 0)
        #expect(await cache.consume(videoId: "gateVid0001").sponsorSegments == nil)

        await cache.prefetch(
            videoId: "gateVid0002", sponsorCategories: [.sponsor], deArrow: true, authToken: nil)
        await cache.awaitPrefetch(videoId: "gateVid0002")
        #expect(CountingURLProtocol.count("skipSegments") == 1)
        #expect(CountingURLProtocol.count("branding") == 1)
    }

    @Test("Topic channel pages are reused for 5 minutes")
    func topicChannelMemo() async throws {
        let renderer: [String: Any] = ["videoId": "topicVid001", "title": ["runs": [["text": "T"]]]]
        let json: [String: Any] = [
            "contents": [
                "sectionListRenderer": [
                    "contents": [["itemSectionRenderer": ["contents": [["videoRenderer": renderer]]]]]
                ]
            ]
        ]
        CountingURLProtocol.reset(body: try JSONSerialization.data(withJSONObject: json))
        let api = InnerTubeAPI(authToken: nil, session: stubSession())
        let first = try await api.fetchMusic()
        let second = try await api.fetchMusic()
        #expect(first.videos.map(\.id) == ["topicVid001"])
        #expect(second.videos.map(\.id) == ["topicVid001"])
        #expect(CountingURLProtocol.count("/browse") == 1)
    }
}
