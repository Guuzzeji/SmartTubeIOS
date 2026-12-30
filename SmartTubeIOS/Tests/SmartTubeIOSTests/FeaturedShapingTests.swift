import Foundation
import Testing

@testable import SmartTubeIOSCore

// Featured: the account's YouTube home when signed in (paging in HomeFeedTests), the topic mix
// when signed out without follows. The related-video loop is covered by RecommendationLoopTests.

@Suite("Featured")
@MainActor
struct FeaturedShapingTests {

    @MainActor
    private final class Settings: BrowseSettingsProviding {
        var hideMostRelevantSection = false
        var hideWatchedVideos = true
        var hideWatchedThreshold = 0.9
    }

    private func video(_ id: String, channel: String = "c", progress: Double? = nil) -> Video {
        Video(id: id, title: id, channelTitle: channel, channelId: channel, watchProgress: progress)
    }

    private func makeHistory() -> LocalWatchHistoryStore {
        LocalWatchHistoryStore(defaults: UserDefaults(suiteName: "FeaturedShapingTests-\(UUID().uuidString)")!)
    }

    private func load(
        _ mock: MockInnerTubeAPI, history: LocalWatchHistoryStore, signedIn: Bool = true
    ) async
        -> BrowseViewModel
    {
        let section = BrowseSection(type: .home)
        let vm = BrowseViewModel(api: mock, initialSection: section, localHistory: history)
        vm.setSettingsProvider(Settings())
        if signedIn { await vm.updateAuthToken("fake-token") }
        vm.loadContent(for: section, refresh: true, source: "test")
        await vm.awaitFetch()
        return vm
    }

    @Test func signedInShowsOnlyTheHomeFeedWithoutWatchedVideos() async {
        let mock = MockInnerTubeAPI()
        mock.homeShelvesResult = HomeShelves(shelves: [
            VideoGroup(
                title: "Recommended",
                videos: [
                    video("h1", channel: "a"), video("watched", progress: 0.95), video("h2", channel: "a"),
                    video("h3", channel: "a"),
                ])
        ])
        let history = makeHistory()
        history.record(video("seed"))
        let vm = await load(mock, history: history)

        // All three videos of one channel stay: the cap of two is for the related-video loop.
        #expect(vm.videoGroups.flattenedUniqueVideos.map(\.id) == ["h1", "h2", "h3"])
        #expect(!mock.calls.contains { $0.method == "fetchNextInfo" })
        #expect(vm.hasReachedEnd)
    }

    @Test func signedOutSeedsFromFollowedChannelsBeforeTopicMix() async {
        let mock = MockInnerTubeAPI()
        mock.musicResult = VideoGroup(title: "Music", videos: [video("music")])
        let vm = await load(mock, history: makeHistory(), signedIn: false)
        // No follows on this device: the topic mix.
        #expect(vm.videoGroups.flattenedUniqueVideos.map(\.id) == ["music"])
    }
}
