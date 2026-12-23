import Foundation

// MARK: - ReturnYouTubeDislike
//
// Like and dislike counts from the Return YouTube Dislike database
// (https://returnyoutubedislike.com). YouTube hides dislike counts; this community API
// keeps archived counts and estimates new ones from its extension users' votes.

public enum ReturnYouTubeDislike {
    public struct Votes: Decodable, Sendable, Equatable {
        public let likes: Int
        public let dislikes: Int
    }

    /// The counts for `videoId`, or nil when the request fails (the chips then show
    /// plain "Like"/"Dislike").
    public static func votes(videoId: String, session: URLSession = .shared) async -> Votes? {
        var comps = URLComponents(string: "https://returnyoutubedislikeapi.com/votes")
        comps?.queryItems = [URLQueryItem(name: "videoId", value: videoId)]
        guard let url = comps?.url, let (data, _) = try? await session.data(from: url) else { return nil }
        return try? JSONDecoder().decode(Votes.self, from: data)
    }
}
