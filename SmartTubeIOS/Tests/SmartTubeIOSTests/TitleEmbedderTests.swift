import Foundation
import Testing

@testable import SmartTubeIOS
@testable import SmartTubeIOSCore

// Runs Apple's word model, which ships with iOS: guards that titles really get vectors on the
// simulator, and that `FeedTuning`'s limits fit them.

@Suite("Title embedder")
struct TitleEmbedderTests {

    private func candidates(_ titles: [String]) async -> [FeedOrder.Candidate] {
        let vectors = await TitleEmbedder().vectors(for: titles)
        return zip(titles, vectors).enumerated().map { index, pair in
            FeedOrder.Candidate(
                video: Video(id: pair.0, title: pair.0, channelTitle: ""), place: index, vector: pair.1)
        }
    }

    @Test func similarTitlesPassTheLimitAndUnrelatedOnesDoNot() async throws {
        let list = await candidates([
            "Funny cartoon episodes compilation", "Best cartoon moments and episodes", "Basketball playoffs highlights",
        ])
        try #require(list.allSatisfy { $0.vector != nil })
        #expect(FeedOrder.similarity(list[0], list[1]) > FeedTuning.similarThreshold)
        #expect(FeedOrder.similarity(list[0], list[2]) < FeedTuning.unrelatedSimilarity)
    }

    @Test func titlesItCannotReadHaveNoVector() async {
        let vectors = await TitleEmbedder().vectors(for: ["", "🔥🔥", "最新のニュースをお届けします"])
        #expect(vectors.allSatisfy { $0 == nil })
    }
}
