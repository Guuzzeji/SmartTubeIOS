import SmartTubeIOSCore
import SwiftUI

// MARK: - PlaylistView
//
// Shows the videos inside a user playlist.
// Mirrors the Android `PlaylistFragment`.

public struct PlaylistView: View {
    public let playlistId: String
    public let playlistTitle: String

    @Environment(\.innerTubeAPI) private var api
    @Environment(\.dismiss) private var dismiss
    @State private var vm: PlaylistViewModel
    @Environment(PlayerRouter.self) private var playerRouter
    /// Rows' toasts, shown here so a removed Watch later row's toast stays (QA-098).
    @State private var toast: String?

    public init(playlistId: String, playlistTitle: String, api: InnerTubeAPI) {
        self.playlistId = playlistId
        self.playlistTitle = playlistTitle
        _vm = State(initialValue: PlaylistViewModel(api: api))
    }

    public var body: some View {
        // A real container, not Group, so the swap below animates as one.
        ZStack {
            if vm.isLoading && vm.videos.isEmpty {
                VideoFeedSkeleton()
            } else if vm.videos.isEmpty {
                emptyState
            } else {
                content.transition(.blurReplace)
            }
        }
        .animation(AppMotion.reveal, value: vm.isLoading && vm.videos.isEmpty)
        .navigationTitle(playlistTitle)
        .environment(\.hostToast, $toast)
        .toast(message: $toast)
        .toolbar {
            if playlistId == CurrentQueueStore.playlistID {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        Task {
                            await CurrentQueueStore.shared.clear()
                            dismiss()
                        }
                    } label: {
                        Label("Clear queue", systemImage: "trash")
                    }
                }
            }
        }
        .onAppear {
            vm.load(playlistId: playlistId)
        }
    }

    private var content: some View {
        List {
            header
            ForEach(vm.videos) { video in
                VideoRow(video: video, currentPlaylistId: playlistId) {
                    Task { @MainActor in
                        let captured = vm.videos
                        await CurrentQueueStore.shared.replaceAll(with: captured)
                        let startIdx = video.playlistIndex ?? captured.firstIndex(where: { $0.id == video.id }) ?? 0
                        let toPlay = await CurrentQueueStore.shared.videoAt(index: startIdx) ?? video
                        playerRouter.open(video: toPlay, api: api)
                    }
                }
                .onAppear { vm.loadMoreIfNeeded(lastVideo: video) }
            }
            if vm.isLoading {
                VideoCardSkeleton()
                    .shimmer()
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 12, leading: 0, bottom: 16, trailing: 0))
            } else if vm.error != nil, let last = vm.videos.last {
                LoadMoreRetryFooter { vm.loadMoreIfNeeded(lastVideo: last) }
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .accessibilityIdentifier("playlistView.feed")
        .refreshable { vm.load(playlistId: playlistId, refresh: true) }
    }

    /// Title in full (the inline bar truncates it) and, once every page is in, the count (QA-036).
    /// ponytail: no owner line; the playlist response's header isn't parsed yet.
    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(playlistTitle)
                .font(.title2.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            if !vm.hasMorePages {
                Text(Video.countText(vm.videos.count))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        .accessibilityIdentifier(AccessibilityID.Playlist.header)
    }

    @ViewBuilder private var emptyState: some View {
        if vm.error != nil {
            FeedEmptyState(content: .loadFailed(), retry: { vm.load(playlistId: playlistId) })
        } else {
            FeedEmptyState(
                content: .init(title: "No videos", text: "This playlist is empty", symbol: AppSymbol.playlists))
        }
    }
}
