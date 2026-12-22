import SmartTubeIOSCore
import SwiftUI

// MARK: - BrowseFeedList
//
// One flat list of VideoRows over a BrowseViewModel section: pull to refresh, infinite
// scroll through the view model's continuation logic, and plain empty/error states.
// Playlist placeholders (Playlists section) push PlaylistView instead of playing.

struct BrowseFeedList: View {
    let vm: BrowseViewModel
    let accessibilityID: String
    var emptyText = "No videos yet"
    /// Adds a Search button to the empty state (Subscriptions).
    var showsSearchShortcut = false

    var body: some View {
        let videos = vm.videoGroups.flattenedUniqueVideos
        Group {
            if videos.isEmpty {
                if vm.isLoading {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    FeedEmptyState(
                        text: vm.error == nil ? emptyText : "Can't load videos. Pull to retry",
                        showsSearchShortcut: showsSearchShortcut)
                }
            } else {
                List {
                    ForEach(videos) { video in
                        row(video)
                            .onAppear {
                                if video.id == videos.last?.id { vm.loadMoreIfNeeded(lastVideo: video) }
                            }
                    }
                    if vm.isLoading {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .listRowSeparator(.hidden)
                    }
                }
                .listStyle(.plain)
                .accessibilityIdentifier(accessibilityID)
            }
        }
        .refreshable { vm.loadContent(refresh: true, source: "pullToRefresh") }
    }

    @ViewBuilder private func row(_ video: Video) -> some View {
        if video.playlistId == video.id {
            NavigationLink(value: PlaylistDestination(playlistId: video.id, title: video.title)) {
                VideoRowLabel(video: video)
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        } else {
            VideoRow(video: video)
        }
    }
}

// MARK: - FeedEmptyState

/// Scrollable (so pull to refresh still works) one-line empty state.
struct FeedEmptyState: View {
    let text: String
    var showsSearchShortcut = false

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Text(text)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if showsSearchShortcut {
                    Button("Search") {
                        NotificationCenter.default.post(name: .navigateToSearch, object: nil)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier(AccessibilityID.Feed.emptySearchButton)
                }
            }
            .padding(16)
            .containerRelativeFrame(.vertical)
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier(AccessibilityID.Feed.emptyState)
    }
}
