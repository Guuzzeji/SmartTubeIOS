import SmartTubeIOSCore
import SwiftUI

// MARK: - CommentsListView

/// Every comment of a video: the next page loads as the list reaches its end, and each
/// thread's replies expand under it, indented to the comment's text column.
struct CommentsListView: View {
    let controller: CommentsController

    @State private var expanded: Set<String> = []

    /// Replies sit in the comment's text column: avatar plus its gap.
    private static let replyIndent: CGFloat = 36 + CommentRowView.avatarGap
    private static let replyAvatar: CGFloat = 24

    var body: some View {
        if controller.comments.isEmpty {
            Group {
                if controller.isLoading {
                    ProgressView()
                } else if controller.loadFailed {
                    FeedEmptyState(content: .loadFailed("comments"), retry: controller.retry)
                } else {
                    Text("No comments yet")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // A lazy stack, not a List: List kept a thread's old row height when its
            // replies loaded and centered the taller content in it, leaving a blank band.
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(controller.comments) { comment in
                        VStack(alignment: .leading, spacing: 12) {
                            CommentRowView(comment: comment)
                            if comment.repliesToken != nil {
                                repliesToggle(comment)
                            }
                            if expanded.contains(comment.id) {
                                replies(comment)
                            }
                        }
                        .padding(16)
                        Divider().padding(.leading, 16 + Self.replyIndent)
                    }
                    if controller.loadMoreFailed {
                        LoadMoreRetryFooter(retry: controller.loadMore)
                    } else if controller.hasMore {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(16)
                            // Keyed by the count so it fires again if the new page still
                            // leaves the spinner on screen.
                            .task(id: controller.comments.count) { controller.loadMore() }
                    }
                }
            }
        }
    }

    private func repliesToggle(_ comment: Comment) -> some View {
        let isExpanded = expanded.contains(comment.id)
        return Button {
            if isExpanded {
                expanded.remove(comment.id)
            } else {
                expanded.insert(comment.id)
                if controller.replies[comment.id] == nil { controller.loadReplies(for: comment) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(comment.replyCount == "1" ? "1 reply" : "\(comment.replyCount) replies")
                Image(systemName: isExpanded ? AppSymbol.chevronUp : AppSymbol.chevronDown)
                    .font(.caption.weight(.semibold))
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.primary)
            .frame(minHeight: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, Self.replyIndent)
    }

    @ViewBuilder
    private func replies(_ comment: Comment) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(controller.replies[comment.id] ?? []) { reply in
                CommentRowView(comment: reply, avatarSize: Self.replyAvatar)
            }
            if controller.loadingReplies.contains(comment.id) {
                ProgressView()
            } else if controller.replies[comment.id] != nil, controller.hasMoreReplies(comment) {
                Button("Show more replies") { controller.loadReplies(for: comment) }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(minHeight: 28)
                    .buttonStyle(.plain)
            }
        }
        .padding(.leading, Self.replyIndent)
    }
}
