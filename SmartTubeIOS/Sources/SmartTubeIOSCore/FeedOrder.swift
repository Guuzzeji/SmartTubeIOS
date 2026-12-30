import Foundation

/// Spreads creators and similar videos over a feed without changing which videos are in it.
/// Every waiting video gets a cost: its place in YouTube's order, plus penalties. The cheapest
/// goes next, so when every candidate breaks a rule the least bad one is shown and the feed
/// never stalls. The place counts from the start of the feed, not from the front of the queue:
/// a video held back for long wins in the end instead of piling up with others like it.
/// Weights and window sizes are in `FeedTuning`.
enum FeedOrder {
    struct Candidate: Sendable {
        let video: Video
        /// Position in YouTube's order, counted over the whole feed.
        let place: Int
        /// Unit-length title vector; nil when the title's language has no embedding.
        let vector: [Double]?
        let words: Set<String>

        init(video: Video, place: Int, vector: [Double]? = nil) {
            self.video = video
            self.place = place
            let length = vector.map { $0.reduce(0) { $0 + $1 * $1 }.squareRoot() } ?? 0
            self.vector = length > 0 ? vector?.map { $0 / length } : nil
            words = Set(
                video.title.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 }
            )
        }
    }

    /// Moves the next `count` videos from `pending` to the end of `shown` and returns them.
    static func take(_ count: Int, from pending: inout [Candidate], shown: inout [Candidate]) -> [Video] {
        var page: [Video] = []
        // Each waiting video's similarity to the last shown ones, by place, oldest first. Kept
        // between picks: only the newest one has to be compared, not the whole window again.
        let reach = max(FeedTuning.similarityWindow, FeedTuning.similarWindow - 1)
        var similarities: [Int: [Double]] = [:]
        while page.count < count, !pending.isEmpty {
            let costs = pending.prefix(FeedTuning.orderLookahead).map { candidate in
                let known = similarities[candidate.place] ?? shown.suffix(reach).map { similarity(candidate, $0) }
                similarities[candidate.place] = known
                return Double(candidate.place) + penalty(candidate, similarities: known, after: shown)
            }
            // The first of equal costs wins, so ties keep YouTube's order.
            let next = pending.remove(at: costs.indices.min { costs[$0] < costs[$1] } ?? 0)
            for candidate in pending.prefix(FeedTuning.orderLookahead) {
                guard let known = similarities[candidate.place] else { continue }
                similarities[candidate.place] = (known + [similarity(candidate, next)]).suffix(reach)
            }
            shown.append(next)
            page.append(next.video)
        }
        return page
    }

    private static func penalty(
        _ candidate: Candidate, similarities: [Double], after shown: [Candidate]
    ) -> Double {
        var total = 0.0
        if shown.suffix(FeedTuning.creatorGap).contains(where: { sameCreator($0.video, candidate.video) }) {
            total += FeedTuning.creatorPenalty
        }
        let recent = similarities.suffix(FeedTuning.similarityWindow)
        for (index, similarity) in recent.enumerated() {
            let floor = FeedTuning.unrelatedSimilarity
            let spread = max(0, (similarity - floor) / (1 - floor))
            // The newest of the window counts most.
            total += FeedTuning.similarityWeight * spread * Double(index + 1) / Double(recent.count)
        }
        let alike = similarities.suffix(FeedTuning.similarWindow - 1).count { $0 > FeedTuning.similarThreshold }
        if alike >= FeedTuning.maxSimilarInWindow { total += FeedTuning.similarLimitPenalty }
        return total
    }

    /// By name as well as ID: most TV home tiles name the channel without its ID.
    static func sameCreator(_ lhs: Video, _ rhs: Video) -> Bool {
        if let id = lhs.channelId, id == rhs.channelId { return true }
        return !lhs.channelTitle.isEmpty && lhs.channelTitle == rhs.channelTitle
    }

    /// 0 (unrelated) to 1: cosine of the title vectors, or the share of words in common when
    /// either title has no vector.
    static func similarity(_ lhs: Candidate, _ rhs: Candidate) -> Double {
        if let left = lhs.vector, let right = rhs.vector, left.count == right.count {
            var sum = 0.0
            for index in left.indices { sum += left[index] * right[index] }
            return sum
        }
        let shorter = min(lhs.words.count, rhs.words.count)
        return shorter == 0 ? 0 : Double(lhs.words.intersection(rhs.words).count) / Double(shorter)
    }
}
