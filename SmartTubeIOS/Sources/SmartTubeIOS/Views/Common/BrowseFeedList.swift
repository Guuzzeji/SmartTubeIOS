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
    /// Tab roots (Featured, Subscriptions): the title is the feed's first row and the
    /// navigation bar is hidden, so the title scrolls away with the content. Toggling
    /// the bar on scroll changed the safe area mid-scroll and made the feed jump.
    var header: String? = nil

    var body: some View {
        let videos = vm.videoGroups.flattenedUniqueVideos
        Group {
            if videos.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    headerView
                    if vm.isLoading {
                        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        FeedEmptyState(
                            content: vm.error == nil ? empty : .loadFailed,
                            showsSearchShortcut: showsSearchShortcut && vm.error == nil)
                    }
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 28) {
                        headerView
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
                // An empty bar gives the status bar the system's soft scroll-edge blur.
                .safeAreaBar(edge: .top, spacing: 0) {
                    if header != nil { Color.clear.frame(height: 0) }
                }
            }
        }
        .refreshable { vm.loadContent(refresh: true, source: "pullToRefresh") }
        .toolbarVisibility(header == nil ? .automatic : .hidden, for: .navigationBar)
    }

    @ViewBuilder private var headerView: some View {
        if let header {
            Text(header)
                .font(.title.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                // The VStack's 28pt gap supplies the space below.
                .padding(.horizontal, isEmptyStateHeader ? 16 : 0)
        }
    }

    private var isEmptyStateHeader: Bool { vm.videoGroups.flattenedUniqueVideos.isEmpty }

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
