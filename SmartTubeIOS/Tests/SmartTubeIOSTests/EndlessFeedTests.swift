import Foundation
import Testing

@testable import SmartTubeIOSCore

// Endless feeds (Featured, Popular) go on through their search once their own pages
// run out; finite feeds (Subscriptions) end.

@Suite("Endless feeds")
@MainActor
struct EndlessFeedTests {

    private func load(_ type: BrowseSection.SectionType, _ mock: MockInnerTubeAPI) async -> BrowseViewModel {
        let section = BrowseSection(type: type)
        let vm = BrowseViewModel(api: mock, initialSection: section)
        await vm.updateAuthToken("fake-token")
        vm.loadContent(for: section, refresh: true, source: "test")
        await vm.awaitFetch()
        mock.calls = []  // only what scrolling fetches
        return vm
    }

    private func scrollToEnd(_ vm: BrowseViewModel) async {
        guard let last = vm.videoGroups.last?.videos.last else { return }
        vm.loadMoreIfNeeded(lastVideo: last)
        await vm.awaitFetch()
    }

    private func searches(_ mock: MockInnerTubeAPI) -> [[String]] {
        mock.calls.filter { $0.method == "search" }.map(\.args)
    }

    @Test func popularMovesOnToItsSearchesThenEndsWhenAllRunOut() async {
        let queries = BrowseSection.SectionType.music.endlessSearchQueries
        let mock = MockInnerTubeAPI()
        mock.musicResult = VideoGroup(title: "Music", videos: [Video(id: "music_00001", title: "", channelTitle: "")])
        mock.searchResult = VideoGroup(
            title: "S", videos: [Video(id: "search_0001", title: "", channelTitle: "")], nextPageToken: "s2")
        let vm = await load(.music, mock)

        await scrollToEnd(vm)
        #expect(searches(mock) == [[queries[0], "nil"]])
        #expect(vm.videoGroups.flattenedUniqueVideos.map(\.id) == ["music_00001", "search_0001"])

        mock.searchResult = VideoGroup(title: "S", videos: [Video(id: "search_0002", title: "", channelTitle: "")])
        await scrollToEnd(vm)
        #expect(searches(mock).last == [queries[0], "s2"])

        // The first search ran out: the next one starts.
        mock.searchResult = VideoGroup(title: "S", videos: [Video(id: "search_0003", title: "", channelTitle: "")])
        await scrollToEnd(vm)
        #expect(searches(mock).last == [queries[1], "nil"])

        // Every later search only repeats what is shown, so they are all spent and the feed ends.
        for _ in queries { await scrollToEnd(vm) }
        #expect(searches(mock).filter { $0[1] == "nil" }.map(\.[0]) == queries)
    }

    @Test func featuredPagesThroughRelatedVideosThenFallsBackToSearch() async {
        let mock = MockInnerTubeAPI()
        mock.homeRowsResult = [
            VideoGroup(
                title: "Rec", videos: [Video(id: "home_000001", title: "", channelTitle: "")], nextPageToken: "h2")
        ]
        mock.nextInfoResults = ["home_000001": [Video(id: "rel_0000001", title: "", channelTitle: "")]]
        mock.searchResult = VideoGroup(title: "S", videos: [Video(id: "search_0001", title: "", channelTitle: "")])
        let vm = await load(.home, mock)
        #expect(vm.videoGroups.flattenedUniqueVideos.map(\.id) == ["home_000001", "rel_0000001"])

        // Every seed's related list is already shown, so the loop is spent and the home
        // continuation token is never used: the feed moves on to "popular".
        await scrollToEnd(vm)
        #expect(mock.calls.filter { $0.method == "fetchHomeRows" }.isEmpty)
        #expect(searches(mock) == [["popular", "nil"]])
        #expect(vm.videoGroups.flattenedUniqueVideos.last?.id == "search_0001")
    }

    @Test func subscriptionsEnd() async {
        let mock = MockInnerTubeAPI()
        mock.subscriptionsResult = VideoGroup(
            title: "Subs", videos: [Video(id: "subvid_0001", title: "", channelTitle: "")])
        let vm = await load(.subscriptions, mock)

        await scrollToEnd(vm)
        #expect(searches(mock).isEmpty)
        #expect(mock.calls.filter { $0.method == "fetchSubscriptions" }.isEmpty)
    }
}
