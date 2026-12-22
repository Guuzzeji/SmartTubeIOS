import Foundation
import SmartTubeIOSCore

// MARK: - Comments
//
// Shared between PlaybackViewModel (standard player) and TOSPlayerViewModel
// (TOS player) — both fetched top-level comments via InnerTubeAPI with an
// identical "skip if already loaded or in flight" guard. `videoId` is
// supplied per call so each adapter can keep its own video-id resolution
// (`(vm.playerInfo?.video ?? video).id` vs. `self.videoId`).

/// Fetches and caches top-level comments for a video.
@MainActor
@Observable
final class CommentsController {

    private(set) var comments: [Comment] = []
    private(set) var isLoading = false

    private let api: InnerTubeAPI
    private let logError: (String) -> Void

    init(api: InnerTubeAPI, logError: @escaping (String) -> Void = { _ in }) {
        self.api = api
        self.logError = logError
    }

    /// The video `comments` belong to (or are loading for).
    private var videoId: String?

    /// Fetches top-level comments for `videoId`. No-op if they're already loaded or in
    /// flight for that video; a different video replaces them.
    func load(videoId: String) {
        guard videoId != self.videoId else { return }
        self.videoId = videoId
        comments = []
        isLoading = true
        Task {
            do {
                let fetched = try await api.fetchComments(videoId: videoId)
                if self.videoId == videoId { comments = fetched }
            } catch {
                logError("fetchComments failed: \(String(describing: error))")
                if self.videoId == videoId { self.videoId = nil }  // allow a retry
            }
            if self.videoId == videoId || self.videoId == nil { isLoading = false }
        }
    }
}
