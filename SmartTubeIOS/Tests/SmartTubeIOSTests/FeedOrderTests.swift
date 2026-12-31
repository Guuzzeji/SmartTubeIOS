import Foundation
import Testing

@testable import SmartTubeIOSCore

// The order of signed-in Featured: creators and similar titles are spread out, nothing is
// lost, and the feed never stalls when every video breaks a rule.

@Suite("Feed order")
struct FeedOrderTests {

    private func candidate(
        _ id: String, place: Int = 0, creator: String? = nil, channelId: String? = nil, title: String = "",
        vector: [Double]? = nil
    ) -> FeedOrder.Candidate {
        .init(
            video: Video(id: id, title: title, channelTitle: creator ?? id, channelId: channelId), place: place,
            vector: vector)
    }

    private func order(_ list: [FeedOrder.Candidate]) -> [Video] {
        var pending = list.enumerated().map {
            FeedOrder.Candidate(video: $1.video, place: $0, vector: $1.vector)
        }
        var shown: [FeedOrder.Candidate] = []
        return FeedOrder.take(list.count, from: &pending, shown: &shown)
    }

    @Test func unrelatedVideosKeepYouTubesOrder() {
        #expect(order((0..<30).map { candidate("v\($0)") }).map(\.id) == (0..<30).map { "v\($0)" })
    }

    @Test func creatorsWithoutAnIdAreKeptApart() {
        // Three videos of one creator first, then others.
        let list = (0..<3).map { candidate("a\($0)", creator: "A") } + (0..<20).map { candidate("v\($0)") }
        let places = order(list).enumerated().filter { $0.element.channelTitle == "A" }.map(\.offset)
        #expect(places.count == 3)
        #expect(zip(places, places.dropFirst()).allSatisfy { $1 - $0 > FeedTuning.creatorGap })
    }

    @Test func creatorsMatchByIdOrName() {
        func video(_ name: String, _ id: String?) -> Video {
            Video(id: "x", title: "", channelTitle: name, channelId: id)
        }
        #expect(FeedOrder.sameCreator(video("Old name", "UC1"), video("New name", "UC1")))
        #expect(FeedOrder.sameCreator(video("Same", "UC1"), video("Same", nil)))
        #expect(!FeedOrder.sameCreator(video("", nil), video("", nil)))
    }

    @Test func similarVideosAreLimitedInAnyTen() {
        /// One axis per topic: vectors on different axes are unrelated.
        func axis(_ index: Int) -> [Double] { (0..<50).map { $0 == index ? 1 : 0 } }
        let alike = (0..<12).map { candidate("s\($0)", vector: axis(0)) }
        let others = (0..<48).map { candidate("v\($0)", vector: axis($0 + 1)) }
        let ids = order(alike + others).map(\.id)
        #expect(Set(ids).count == 60)
        for start in 0...(ids.count - FeedTuning.similarWindow) {
            let count = ids[start..<(start + FeedTuning.similarWindow)].count { $0.hasPrefix("s") }
            #expect(count <= FeedTuning.maxSimilarInWindow)
        }
    }

    @Test func neverStallsWhenEveryVideoBreaksEveryRule() {
        let list = (0..<25).map { candidate("v\($0)", creator: "A", title: "same words here", vector: [1, 0]) }
        #expect(order(list).map(\.id) == (0..<25).map { "v\($0)" })
    }

    @Test func titlesWithoutAVectorCompareByWords() {
        let song = candidate("1", title: "Canción de Navidad", vector: nil)
        #expect(FeedOrder.similarity(song, candidate("2", title: "navidad canción feliz", vector: [1, 0])) == 1)
        #expect(FeedOrder.similarity(song, candidate("3", title: "Receta rápida")) == 0)
        #expect(FeedOrder.similarity(song, candidate("4", title: "")) == 0)
    }

    @Test func rulesCarryOverBetweenPages() {
        var shown: [FeedOrder.Candidate] = []
        var pending = [candidate("a0", creator: "A")]
        _ = FeedOrder.take(1, from: &pending, shown: &shown)
        pending = [candidate("a1", place: 1, creator: "A"), candidate("v0", place: 2)]
        #expect(FeedOrder.take(1, from: &pending, shown: &shown).map(\.id) == ["v0"])
        #expect(pending.map(\.video.id) == ["a1"])
    }
}
