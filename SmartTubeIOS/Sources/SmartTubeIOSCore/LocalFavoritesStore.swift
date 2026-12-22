import Foundation
import Observation

// MARK: - LocalFavoritesStore
//
// Device-wide Favorites list (the 2011 app's star). Kept on-device in UserDefaults,
// independent of any Google account, so it works signed out and survives account
// switches. Same shape as LocalWatchHistoryStore: a @MainActor @Observable store so
// rows and context menus can read `contains` synchronously.

@Observable
@MainActor
public final class LocalFavoritesStore {
    public static let shared = LocalFavoritesStore()

    private static let defaultsKey = "com.smarttube.localFavorites"

    /// Most recently favorited first, unique by video id.
    public private(set) var videos: [Video] = []

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.defaultsKey),
            let decoded = try? JSONDecoder().decode([Video].self, from: data)
        {
            videos = decoded
        }
    }

    public func contains(_ videoId: String) -> Bool {
        videos.contains { $0.id == videoId }
    }

    /// Adds `video` to the front. Only identity and display fields are kept, so
    /// per-fetch state such as feedback tokens is never replayed from disk.
    public func add(_ video: Video) {
        guard !contains(video.id) else { return }
        let slim = Video(
            id: video.id, title: video.title, channelTitle: video.channelTitle,
            channelId: video.channelId, thumbnailURL: video.thumbnailURL,
            duration: video.duration, viewCount: video.viewCount, publishedAt: video.publishedAt,
            publishedTimeText: video.publishedTimeText, isLive: video.isLive)
        videos.insert(slim, at: 0)
        persist()
    }

    public func remove(_ videoId: String) {
        videos.removeAll { $0.id == videoId }
        persist()
    }

    public func toggle(_ video: Video) {
        if contains(video.id) { remove(video.id) } else { add(video) }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(videos) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }
}
