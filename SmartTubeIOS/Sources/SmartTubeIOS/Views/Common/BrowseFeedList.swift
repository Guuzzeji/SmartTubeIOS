import SmartTubeIOSCore
import SwiftUI

// MARK: - BrowseFeedList
//
// One flat list of video cards over a BrowseViewModel section: pull to refresh, infinite
// scroll through the view model's continuation logic, and plain empty/error states.
// Playlist placeholders (Playlists section) push PlaylistView instead of playing.

struct BrowseFeedList: View {
    let vm: BrowseViewModel
    let accessibilityID: String
    var empty = FeedEmptyState.Content(title: "No videos yet", text: "", symbol: AppSymbol.playRectangle)
    /// Adds a Search button to the empty state (Subscriptions).
    var showsSearchShortcut = false
    /// Shows the navigation bar only at the very top (Featured). Otherwise it hides
    /// while scrolling down and comes back on any scroll up, like the tab bar.
    var showsBarOnlyAtTop = false
    @State private var isBarHidden = false

    var body: some View {
        let videos = vm.videoGroups.flattenedUniqueVideos
        Group {
            if videos.isEmpty {
                if vm.isLoading {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    FeedEmptyState(
                        content: vm.error == nil ? empty : .loadFailed,
                        showsSearchShortcut: showsSearchShortcut && vm.error == nil)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 28) {
                        ForEach(videos) { video in
                            item(video)
                                .onAppear {
                                    if video.id == videos.last?.id { vm.loadMoreIfNeeded(lastVideo: video) }
                                }
                        }
                        if vm.isLoading {
                            ProgressView().frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
                .accessibilityIdentifier(accessibilityID)
                // Distance scrolled from the top; unaffected by the bar's own inset change.
                .onScrollGeometryChange(for: CGFloat.self) {
                    $0.contentOffset.y + $0.contentInsets.top
                } action: {
                    old, new in
                    let hide: Bool
                    if showsBarOnlyAtTop {
                        hide = new > 8
                    } else {
                        guard abs(new - old) > 6 else { return }
                        hide = new > old && new > 80
                    }
                    if hide != isBarHidden { withAnimation(AppMotion.standard) { isBarHidden = hide } }
                }
                .toolbarVisibility(isBarHidden ? .hidden : .visible, for: .navigationBar)
            }
        }
        .refreshable { vm.loadContent(refresh: true, source: "pullToRefresh") }
    }

    @ViewBuilder private func item(_ video: Video) -> some View {
        if video.playlistId == video.id {
            NavigationLink(value: PlaylistDestination(playlistId: video.id, title: video.title)) {
                VideoRowLabel(video: video)
            }
            .buttonStyle(.plain)
        } else {
            VideoRow(video: video, style: .card)
        }
    }
}

// MARK: - FeedEmptyState

/// Scrollable (so pull to refresh still works) empty state.
struct FeedEmptyState: View {
    struct Content {
        var title: String
        var text: String
        var symbol: String

        static let loadFailed = Content(
            title: "Can't load videos", text: "Check your connection, then pull to retry", symbol: AppSymbol.offline)
    }

    let content: Content
    var showsSearchShortcut = false

    var body: some View {
        ScrollView {
            ContentUnavailableView {
                Label(content.title, systemImage: content.symbol)
            } description: {
                if !content.text.isEmpty { Text(content.text) }
            } actions: {
                if showsSearchShortcut {
                    Button("Find channels") {
                        NotificationCenter.default.post(name: .navigateToSearch, object: nil)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .accessibilityIdentifier(AccessibilityID.Feed.emptySearchButton)
                }
            }
            .containerRelativeFrame(.vertical)
        }
        .accessibilityIdentifier(AccessibilityID.Feed.emptyState)
    }
}
