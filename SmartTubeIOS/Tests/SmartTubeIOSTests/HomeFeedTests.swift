import Foundation
import Testing

@testable import SmartTubeIOSCore

// Signed-in Featured: shelf parsing, the order sources load in, and how the feed ends or fails.

@Suite("Home feed")
@MainActor
struct HomeFeedTests {

    private func videos(_ prefix: String, _ count: Int) -> [Video] {
        (0..<count).map { Video(id: "\(prefix)\($0)", title: "", channelTitle: "\(prefix)\($0)") }
    }

    private func feed(_ mock: MockInnerTubeAPI) -> HomeFeed {
        HomeFeed(api: mock, embedTitles: nil) { videos, excluding in
            var seen = excluding
            return videos.filter { seen.insert($0.id).inserted }
        }
    }

    private func readAll(_ feed: HomeFeed) async throws -> [String] {
        var ids: [String] = []
        while feed.hasMore { ids += try await feed.nextPage().map(\.id) }
        return ids
    }

    nonisolated private func tile(_ id: String) -> [String: Any] {
        [
            "tileRenderer": [
                "contentType": "TILE_CONTENT_TYPE_VIDEO",
                "onSelectCommand": ["watchEndpoint": ["videoId": id]],
                "metadata": ["tileMetadataRenderer": ["title": ["simpleText": id]]],
            ]
        ]
    }

    nonisolated private func shelf(_ title: String, _ ids: [String], token: String?) -> [String: Any] {
        var list: [String: Any] = ["items": ids.map(tile)]
        if let token { list["continuations"] = [["nextContinuationData": ["continuation": token]]] }
        let lockup = ["avatarLockupRenderer": ["title": ["runs": [["text": title]]]]]
        return [
            "shelfRenderer": [
                "headerRenderer": ["shelfHeaderRenderer": ["avatarLockup": lockup]],
                "content": ["horizontalListRenderer": list],
            ]
        ]
    }

    /// A home response: the first page, or a later one, which wraps the same list differently.
    nonisolated private func homePage(isFirst: Bool) -> [String: Any] {
        let list: [String: Any] = [
            "contents": [
                shelf("Recommended", ["video000001"], token: "row1"), shelf("Empty", [], token: nil),
                shelf("Games", ["video000002"], token: nil),
            ],
            "continuations": [["nextContinuationData": ["continuation": "page2"]]],
        ]
        guard isFirst else { return ["continuationContents": ["sectionListContinuation": list]] }
        let surface = ["tvSurfaceContentRenderer": ["content": ["sectionListRenderer": list]]]
        return ["contents": ["tvBrowseRenderer": ["content": surface]]]
    }

    @Test(arguments: [true, false])
    nonisolated func parserKeepsShelfAndPageTokensApart(isFirst: Bool) async {
        let page = await InnerTubeAPI().parseHomeShelves(from: homePage(isFirst: isFirst))
        #expect(page.nextPageToken == "page2")
        #expect(page.shelves.map(\.title) == ["Recommended", "Games"])
        #expect(page.shelves.map(\.nextPageToken) == ["row1", nil])
        #expect(page.shelves.map { $0.videos.map(\.id) } == [["video000001"], ["video000002"]])
    }

    @Test func loadsRecommendedThenOtherShelvesThenMoreOfEachAndEnds() async throws {
        let mock = MockInnerTubeAPI()
        mock.homeShelvesResult = HomeShelves(
            shelves: [
                VideoGroup(title: "Games", videos: videos("g", 2), nextPageToken: "games2"),
                VideoGroup(title: "Recommended", videos: videos("r", 2), nextPageToken: "rec2"),
            ], nextPageToken: "page2")
        mock.homeContinuations = [
            "rec2": VideoGroup(videos: videos("r", 4)),  // repeats r0 and r1
            "games2": VideoGroup(videos: videos("gg", 2)),
            "music2": VideoGroup(videos: videos("mm", 2)),
        ]
        mock.homeShelfPages = [
            "page2": HomeShelves(shelves: [VideoGroup(title: "Music", videos: videos("m", 1), nextPageToken: "music2")])
        ]
        let feed = feed(mock)
        #expect(
            try await readAll(feed) == ["r0", "r1", "r2", "r3", "g0", "g1", "m0", "gg0", "mm0", "gg1", "mm1"])
        #expect(try await feed.nextPage().isEmpty)
    }

    @Test func worksWithoutARecommendedShelf() async throws {
        let mock = MockInnerTubeAPI()
        mock.homeShelvesResult = HomeShelves(shelves: [
            VideoGroup(title: "Games", videos: videos("g", 1)), VideoGroup(title: "Music", videos: videos("m", 1)),
        ])
        #expect(try await readAll(feed(mock)) == ["g0", "m0"])
    }

    @Test func firstPageDoesNotWaitForTheWholeFeed() async throws {
        let mock = MockInnerTubeAPI()
        mock.homeShelvesResult = HomeShelves(shelves: [
            VideoGroup(title: "Recommended", videos: videos("r", FeedTuning.firstPagePool), nextPageToken: "rec2")
        ])
        mock.homeContinuations = ["rec2": VideoGroup(videos: videos("s", 1))]
        let feed = feed(mock)
        let page = try await feed.nextPage()
        #expect(page.count == FeedTuning.featuredPageSize)
        #expect(!mock.calls.contains { $0.method == "fetchHome" })
        await feed.awaitPrefetch()
        #expect(mock.calls.contains { $0.method == "fetchHome" && $0.args == ["rec2"] })
    }

    @Test func failedRequestShowsWhatIsLoadedThenThrowsThenResumes() async throws {
        let mock = MockInnerTubeAPI()
        mock.homeShelvesResult = HomeShelves(shelves: [
            VideoGroup(title: "Recommended", videos: videos("r", 2), nextPageToken: "rec2")
        ])
        mock.homeContinuations = ["rec2": VideoGroup(videos: videos("s", 1))]
        mock.failingTokens = ["rec2"]
        let feed = feed(mock)
        #expect(try await feed.nextPage().map(\.id) == ["r0", "r1"])
        await #expect(throws: APIError.self) { try await feed.nextPage() }
        #expect(feed.hasMore)

        mock.failingTokens = []
        #expect(try await feed.nextPage().map(\.id) == ["s0"])
        #expect(!feed.hasMore)
    }

    @Test func oneFailingShelfDoesNotBlockTheOthers() async throws {
        let mock = MockInnerTubeAPI()
        mock.homeShelvesResult = HomeShelves(shelves: [
            VideoGroup(title: "Games", videos: videos("g", 1), nextPageToken: "games2"),
            VideoGroup(title: "Music", videos: videos("m", 1), nextPageToken: "music2"),
        ])
        mock.homeContinuations = ["music2": VideoGroup(videos: videos("mm", 1))]
        mock.failingTokens = ["games2"]
        #expect(try await feed(mock).nextPage().map(\.id) == ["g0", "m0", "mm0"])
    }

    @Test func tokensThatNeverEndStopAtTheRequestLimit() async throws {
        let mock = MockInnerTubeAPI()
        let again = HomeShelves(shelves: [VideoGroup(title: "Games", videos: videos("g", 1))], nextPageToken: "loop")
        mock.homeShelvesResult = again
        mock.homeShelfPages = ["loop": again]
        #expect(try await readAll(feed(mock)) == ["g0"])
        #expect(mock.calls.count == FeedTuning.maxHomeRequests)
    }

    @Test func failedRefreshKeepsPagingTheOldFeedAndNeverSearches() async throws {
        let mock = MockInnerTubeAPI()
        mock.homeShelvesResult = HomeShelves(shelves: [
            VideoGroup(title: "Recommended", videos: videos("r", 30))
        ])
        let vm = BrowseViewModel(api: mock, initialSection: BrowseSection(type: .home))
        await vm.updateAuthToken("token")
        await vm.awaitFetch()
        #expect(!vm.hasReachedEnd)

        mock.errorToThrow = APIError.httpError(500)
        vm.loadContent(refresh: true, keepContent: true, source: "test")
        await vm.awaitFetch()
        #expect(vm.error != nil)
        mock.errorToThrow = nil
        vm.loadMoreIfNeeded(lastVideo: try #require(vm.videoGroups.flattenedUniqueVideos.last))
        await vm.awaitFetch()
        #expect(vm.videoGroups.flattenedUniqueVideos.count == 30)
        #expect(vm.hasReachedEnd)
        #expect(!mock.calls.contains { $0.method == "search" })
    }

    @Test func signingOutClearsTheEndState() async {
        let mock = MockInnerTubeAPI()
        mock.homeShelvesResult = HomeShelves(shelves: [VideoGroup(title: "Recommended", videos: videos("r", 1))])
        mock.musicResult = VideoGroup(title: "Music", videos: videos("music", 1))
        let vm = BrowseViewModel(api: mock, initialSection: BrowseSection(type: .home))
        await vm.updateAuthToken("token")
        await vm.awaitFetch()
        #expect(vm.hasReachedEnd)
        await vm.updateAuthToken(nil)
        await vm.awaitFetch()
        #expect(!vm.hasReachedEnd)
        #expect(vm.videoGroups.flattenedUniqueVideos.map(\.id) == ["music0"])
    }
}
