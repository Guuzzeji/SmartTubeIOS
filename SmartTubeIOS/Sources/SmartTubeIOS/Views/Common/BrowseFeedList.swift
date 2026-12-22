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
    /// Tab roots (Featured, Subscriptions): the title sits at the leading edge of a
    /// compact, always-visible bar, which also gives the native scroll-edge fade. (A
    /// bar toggled on scroll changed the safe area mid-scroll and made the feed jump;
    /// a large title left a tall empty band above the feed.)
    var header: String? = nil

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
                    LazyVStack(alignment: .leading, spacing: 28) {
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
                    // Cards are full bleed; playlist rows pad themselves.
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
                .accessibilityIdentifier(accessibilityID)
            }
        }
        .refreshable { vm.loadContent(refresh: true, source: "pullToRefresh") }
        .toolbar {
            if let header {
                ToolbarItem(placement: .topBarLeading) {
                    // Large-title size, like Account and Search, inside the compact bar.
                    Text(header)
                        .font(.largeTitle.bold())
                        .fixedSize()
                        .accessibilityAddTraits(.isHeader)
                }
                .sharedBackgroundVisibility(.hidden)
                // Hides the centered inline title; navigationTitle still names the back button.
                ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
            }
        }
        .navigationBarTitleDisplayMode(header == nil ? .automatic : .inline)
    }

    @ViewBuilder private func item(_ video: Video) -> some View {
        if video.playlistId == video.id {
            NavigationLink(value: PlaylistDestination(playlistId: video.id, title: video.title)) {
                VideoRowLabel(video: video)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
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
