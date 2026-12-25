import Foundation
import Testing

@testable import SmartTubeIOSCore

// The recommendation loop shared by Featured and the watch page's Up next: pages come from
// the related lists of random shown videos, never repeat what is shown, and stop when spent.

@Suite("Recommendation loop")
@MainActor
struct RecommendationLoopTests {

    private func video(_ id: String) -> Video { Video(id: id, title: id, channelTitle: "c") }

    private func makeLoop(_ mock: MockInnerTubeAPI) -> RecommendationLoop {
        RecommendationLoop(api: mock) { videos, excluding in
            var seen = excluding
            return videos.filter { seen.insert($0.id).inserted }
        }
    }

    @Test func pagesComeFromShownSeedsAndSkipShownIds() async {
        let mock = MockInnerTubeAPI()
        mock.nextInfoResults = ["s1": [video("a"), video("b"), video("shown")], "s2": [video("c"), video("s2")]]
        let loop = makeLoop(mock)
        loop.rememberShown([video("s1"), video("s2")])
        #expect(loop.hasMore)

        let page = await loop.nextPage(shownIds: ["s1", "s2", "shown"])
        // Round robin over both lists; the seed itself and already shown ids are dropped.
        #expect(Set(page.map(\.id)) == ["a", "b", "c"])
        #expect(page.first?.id == "a" || page.first?.id == "c")
        #expect(Set(mock.calls.filter { $0.method == "fetchNextInfo" }.map { $0.args[0] }) == ["s1", "s2"])
    }

    @Test func emptyPoolYieldsNothing() async {
        let loop = makeLoop(MockInnerTubeAPI())
        #expect(!loop.hasMore)
        #expect(await loop.nextPage(shownIds: []).isEmpty)
    }

    @Test func resetDropsBufferAndSeeds() async {
        let mock = MockInnerTubeAPI()
        mock.nextInfoResults = ["s1": [video("a")]]
        let loop = makeLoop(mock)
        loop.rememberShown([video("s1")])
        await loop.buffer([video("x")], excluding: [])
        #expect(loop.bufferedCount == 1)
        loop.reset()
        #expect(loop.bufferedCount == 0)
        #expect(!loop.hasMore)
    }
}
