import NaturalLanguage

/// Turns video titles into vectors on the device, so Featured can tell similar videos apart.
///
/// A title's vector is the average of its words' vectors. Apple's sentence model spreads topics
/// slightly better, but it is missing on the simulator and may be on a phone; the word model
/// ships with iOS. `FeedTuning`'s similarity limits fit this model and must change with it.
///
/// Only English titles: vectors of two languages' models don't compare.
public actor TitleEmbedder {
    public static let shared = TitleEmbedder()

    /// How sure the recognizer must be before a title counts as not English. Titles are short,
    /// so a weak guess is often wrong.
    private static let otherLanguageConfidence = 0.8
    /// Shorter words ("a", "of", "is") say little about the topic.
    private static let minWordLength = 3

    private lazy var embedding = NLEmbedding.wordEmbedding(for: .english)

    /// One vector per title, in order; nil when the title has no known English words.
    public func vectors(for titles: [String]) -> [[Double]?] { titles.map(vector) }

    private func vector(for title: String) -> [Double]? {
        guard let embedding, !isClearlyNotEnglish(title) else { return nil }
        let words = title.lowercased().split { !$0.isLetter }.filter { $0.count >= Self.minWordLength }
        let vectors = words.compactMap { embedding.vector(for: String($0)) }
        guard var sum = vectors.first else { return nil }
        for vector in vectors.dropFirst() {
            for index in sum.indices { sum[index] += vector[index] }
        }
        return sum.map { $0 / Double(vectors.count) }
    }

    private func isClearlyNotEnglish(_ title: String) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(title)
        guard let (language, confidence) = recognizer.languageHypotheses(withMaximum: 1).first else { return false }
        return language != .english && confidence > Self.otherLanguageConfidence
    }
}
