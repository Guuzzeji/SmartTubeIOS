import Foundation
import SmartTubeIOSCore

// MARK: - Comments
//
// Shared between PlaybackViewModel (standard player) and TOSPlayerViewModel
// (TOS player) — both fetched top-level comments via InnerTubeAPI with an
// identical "skip if already loaded or in flight" guard. `videoId` is
// supplied per call so each adapter can keep its own video-id resolution
// (`(vm.playerInfo?.video ?? video).id` vs. `self.videoId`).

/// Fetches and caches a video's comments page by page, and each thread's replies.
@MainActor
@Observable
final class CommentsController {

    private(set) var comments: [Comment] = []
    private(set) var isLoading = false
    /// The first page failed; `retry()` (or `load` for the same video) tries again.
    private(set) var loadFailed = false
    /// A later page failed; paging stops until `loadMore()` is called again (QA-018).
    private(set) var loadMoreFailed = false
    /// Loaded replies per top-level comment id.
    private(set) var replies: [String: [Comment]] = [:]
    /// Threads whose replies are being fetched.
    private(set) var loadingReplies: Set<String> = []

    /// True while another page of top-level comments is available.
    var hasMore: Bool { nextToken != nil }

    private let api: InnerTubeAPI
    private let logError: (String) -> Void

    init(api: InnerTubeAPI, logError: @escaping (String) -> Void = { _ in }) {
        self.api = api
        self.logError = logError
    }

    /// The video `comments` belong to (or are loading for).
    private var videoId: String?
    private var nextToken: String?
    /// The next replies page per thread; absent once a thread's replies are all loaded.
    private var repliesNextToken: [String: String] = [:]

    /// Fetches the first page of top-level comments for `videoId`. No-op if they're
    /// already loaded or in flight for that video; a different video replaces them.
    func load(videoId: String) {
        guard videoId != self.videoId || loadFailed else { return }
        self.videoId = videoId
        loadFailed = false
        loadMoreFailed = false
        comments = []
        replies = [:]
        loadingReplies = []
        repliesNextToken = [:]
        nextToken = nil
        isLoading = true
        Task {
            do {
                let page = try await api.fetchComments(videoId: videoId)
                if self.videoId == videoId {
                    comments = page.comments
                    nextToken = page.nextToken
                }
            } catch {
                logError("fetchComments failed: \(String(describing: error))")
                if self.videoId == videoId { loadFailed = true }
            }
            if self.videoId == videoId { isLoading = false }
        }
    }

    /// Fetches the first page again after it failed.
    func retry() {
        if let videoId { load(videoId: videoId) }
    }

    /// Appends the next page of top-level comments, if any.
    func loadMore() {
        guard !isLoading, let token = nextToken, let videoId else { return }
        isLoading = true
        loadMoreFailed = false
        Task {
            do {
                let page = try await api.fetchComments(continuation: token)
                if self.videoId == videoId {
                    comments += page.comments
                    nextToken = page.nextToken
                }
            } catch {
                logError("fetchComments(continuation:) failed: \(String(describing: error))")
                if self.videoId == videoId { loadMoreFailed = true }
            }
            if self.videoId == videoId { isLoading = false }
        }
    }

    /// True while `comment` has replies that aren't loaded yet.
    func hasMoreReplies(_ comment: Comment) -> Bool {
        replies[comment.id] == nil ? comment.repliesToken != nil : repliesNextToken[comment.id] != nil
    }

    /// Fetches the first (or next) page of replies to `comment`.
    func loadReplies(for comment: Comment) {
        let id = comment.id
        guard !loadingReplies.contains(id), let videoId,
            let token = replies[id] == nil ? comment.repliesToken : repliesNextToken[id]
        else { return }
        loadingReplies.insert(id)
        Task {
            do {
                let page = try await api.fetchComments(continuation: token)
                if self.videoId == videoId {
                    replies[id, default: []] += page.comments
                    repliesNextToken[id] = page.nextToken
                }
            } catch {
                logError("fetch replies failed: \(String(describing: error))")
            }
            if self.videoId == videoId { loadingReplies.remove(id) }
        }
    }
}
