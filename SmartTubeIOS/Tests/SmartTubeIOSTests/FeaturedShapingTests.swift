import Foundation
import Testing

@testable import SmartTubeIOSCore

// Featured recommendation loop: seeds followed by their related videos, watched videos
// hidden, at most two per channel per page, later pages from random seeds of the feed.

@Suite("Featured loop")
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

    @Test func firstPageMixesEachSeedWithItsRelatedVideos() async {
        let mock = MockInnerTubeAPI()
        mock.homeRowsResult = [
            VideoGroup(
                title: "Home",
                videos: [video("h1", channel: "a"), video("h2", channel: "b"), video("watched", progress: 0.95)])
        ]
        mock.nextInfoResults = [
            "h1": (1...4).map { video("r1_\($0)", channel: "r1_\($0)") },
            "h2": [video("r2_1", channel: "same"), video("r2_2", channel: "same"), video("r2_3", channel: "same")],
            "seed": [video("rs_1", channel: "s")],
        ]
        let history = makeHistory()
        history.record(video("seed"))
        let vm = await load(mock, history: history)

        let ids = vm.videoGroups.flattenedUniqueVideos.map(\.id)
        // Each seed, then two of its related; the history seed adds its own. Watched is hidden
        // and never seeds. The rest wait in the buffer.
        #expect(ids == ["h1", "r1_1", "r1_2", "h2", "r2_1", "r2_2", "rs_1"])
        #expect(Set(mock.calls.filter { $0.method == "fetchNextInfo" }.map { $0.args[0] }) == ["h1", "h2", "seed"])

        // Scrolling appends the buffered related videos, one per seed in turn.
        vm.loadMoreIfNeeded(lastVideo: vm.videoGroups.flattenedUniqueVideos.last!)
        await vm.awaitFetch()
        #expect(vm.videoGroups.flattenedUniqueVideos.map(\.id).suffix(3) == ["r1_3", "r2_3", "r1_4"])
    }

    @Test func laterPagesSeedFromShownVideos() async {
        let mock = MockInnerTubeAPI()
        mock.homeRowsResult = [VideoGroup(title: "Home", videos: [video("h1", channel: "a")])]
        mock.nextInfoResults = ["h1": [video("r1", channel: "b")], "r1": [video("r2", channel: "c")]]
        let vm = await load(mock, history: makeHistory())
        #expect(vm.videoGroups.flattenedUniqueVideos.map(\.id) == ["h1", "r1"])

        // Buffer empty: a refill picks seeds from the shown videos (h1, r1) and finds r2.
        vm.loadMoreIfNeeded(lastVideo: vm.videoGroups.flattenedUniqueVideos.last!)
        await vm.awaitFetch()
        #expect(vm.videoGroups.flattenedUniqueVideos.map(\.id) == ["h1", "r1", "r2"])
        #expect(mock.calls.contains { $0.method == "fetchNextInfo" && $0.args == ["r1"] })
    }

    @Test func refreshKeepsRandomShownVideosAsSeeds() async {
        let mock = MockInnerTubeAPI()
        let home = (1...8).map { video("h\($0)", channel: "c\($0)") }
        mock.homeRowsResult = [VideoGroup(title: "Home", videos: home)]
        let vm = await load(mock, history: makeHistory())
        mock.homeRowsResult = [VideoGroup(title: "Home", videos: [video("h9", channel: "z")])]
        mock.nextInfoResults = home.reduce(into: [:]) { $0[$1.id] = [video("rel_\($1.id)", channel: "r_\($1.id)")] }
        mock.calls = []

        vm.loadContent(refresh: true, source: "test")
        await vm.awaitFetch()
        let ids = vm.videoGroups.flattenedUniqueVideos.map(\.id)
        // h9 has no related list; five random pre-refresh videos each contribute theirs.
        #expect(ids.first == "h9")
        #expect(ids.filter { $0.hasPrefix("rel_h") }.count == FeedTuning.refreshSeeds)
        let seeded = mock.calls.filter { $0.method == "fetchNextInfo" }.map { $0.args[0] }
        #expect(seeded.filter { $0 != "h9" }.count == FeedTuning.refreshSeeds)
    }

    @Test func signedOutSeedsFromFollowedChannelsBeforeTopicMix() async {
        let mock = MockInnerTubeAPI()
        mock.musicResult = VideoGroup(title: "Music", videos: [video("music")])
        let vm = await load(mock, history: makeHistory(), signedIn: false)
        // No follows on this device: the topic mix.
        #expect(vm.videoGroups.flattenedUniqueVideos.map(\.id) == ["music"])
    }
}
