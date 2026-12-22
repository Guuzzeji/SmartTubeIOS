import SmartTubeIOSCore
import SwiftUI

// MARK: - WatchView
//
// The watch page, presented in the full-screen player cover (PlayerStateStore
// .fullScreen + landscapePlayerCover). Portrait: the 16:9 PlayerView pinned at the top
// and the video's info below it. Landscape (rotating, or the full screen button):
// the same PlayerView instance fills the screen. Done or a swipe down on the player
// minimizes to the tab bar accessory.

struct WatchView: View {
    let video: Video

    @Environment(PlayerStateStore.self) private var playerState
    @Environment(\.innerTubeAPI) private var api

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            // One VStack in both orientations keeps PlayerView's identity (and its
            // state, such as the full screen lock) across rotation.
            VStack(spacing: 0) {
                if !isLandscape {
                    // Black band under the status bar so the 16:9 player starts below it.
                    Color.black.frame(height: geo.safeAreaInsets.top)
                }
                PlayerView(video: video, api: api)
                    .frame(height: isLandscape ? nil : geo.size.width * 9 / 16)
                if !isLandscape {
                    WatchInfoView(video: playerState.vm.playerInfo?.video ?? video)
                }
            }
            .ignoresSafeArea(.container, edges: isLandscape ? [] : .top)
        }
        .background(Color(.systemBackground))
        .accessibilityIdentifier(AccessibilityID.Watch.page)
    }
}

// MARK: - WatchInfoView

/// Everything below the player: title and stats, channel, actions, description,
/// chapters, Up next and the Comments row.
private struct WatchInfoView: View {
    let video: Video

    @Environment(PlayerStateStore.self) private var playerState
    @Environment(AuthService.self) private var auth
    @Environment(\.innerTubeAPI) private var api
    @State private var isDescriptionExpanded = false
    @State private var showComments = false
    @State private var showPlaylistPicker = false
    @State private var channelAvatarURL: URL?

    private var vm: PlaybackViewModel { playerState.vm }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                titleBlock
                channelRow
                actionRow
                description
                chapters
                upNext
                commentsRow
            }
            .padding(.bottom, 16)
        }
        // Back to the top whenever another video loads in place.
        .id(video.id)
        .sheet(isPresented: $showComments) {
            CommentsSheet(controller: vm.comments)
        }
        .sheet(isPresented: $showPlaylistPicker) {
            PlaylistPickerSheet(
                mode: .copy, video: video, sourcePlaylistId: nil, api: api, onFinished: { _ in })
        }
        .task(id: video.channelId) {
            guard let channelId = video.channelId, !channelId.isEmpty else { return }
            channelAvatarURL = try? await api.fetchChannel(channelId: channelId).channel.thumbnailURL
        }
    }

    // MARK: - Title and stats

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(video.title)
                .font(.title3.weight(.medium))
                .accessibilityIdentifier(AccessibilityID.Watch.title)
            let stats = [video.formattedViewCount, video.ageText() ?? ""].filter { !$0.isEmpty }
            if !stats.isEmpty {
                Text(stats.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier(AccessibilityID.Watch.stats)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    // MARK: - Channel

    private var channelRow: some View {
        HStack(spacing: 12) {
            Button {
                openChannel()
            } label: {
                HStack(spacing: 12) {
                    AvatarImage(url: channelAvatarURL)
                    Text(video.channelTitle)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(video.channelId?.isEmpty ?? true)
            .accessibilityIdentifier(AccessibilityID.Watch.channelRow)
            Spacer(minLength: 0)
            if let channelId = video.channelId, !channelId.isEmpty {
                SubscribeButton(channelId: channelId, title: video.channelTitle, thumbnailURL: channelAvatarURL)
                    .accessibilityIdentifier(AccessibilityID.Watch.subscribeButton)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    /// Minimizes first so the tab's stack, not the cover, shows the channel.
    private func openChannel() {
        guard let channelId = video.channelId, !channelId.isEmpty else { return }
        playerState.minimize()
        NotificationCenter.default.post(
            name: .openChannel, object: nil,
            userInfo: ["channelId": channelId, "channelTitle": video.channelTitle])
    }

    // MARK: - Actions

    private var actionRow: some View {
        let favorites = LocalFavoritesStore.shared
        let isFavorite = favorites.contains(video.id)
        return HStack(spacing: 8) {
            Button {
                favorites.toggle(video)
            } label: {
                actionLabel(
                    isFavorite ? "Favorited" : "Favorite", isFavorite ? AppSymbol.favoriteFilled : AppSymbol.favorite)
            }
            .accessibilityIdentifier(AccessibilityID.Watch.favoriteButton)
            if auth.isSignedIn {
                Button {
                    showPlaylistPicker = true
                } label: {
                    actionLabel("Save", AppSymbol.addToPlaylist)
                }
                .accessibilityIdentifier(AccessibilityID.Watch.playlistButton)
            }
            if let url = video.shareURL {
                ShareLink(item: url) {
                    actionLabel("Share", AppSymbol.share)
                }
                .accessibilityIdentifier(AccessibilityID.Watch.shareButton)
            }
        }
        .buttonStyle(.bordered)
        .tint(.primary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func actionLabel(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.subheadline.weight(.medium))
            .frame(maxWidth: .infinity)
    }

    // MARK: - Description

    @ViewBuilder private var description: some View {
        if let text = video.description, !text.isEmpty {
            Text(descriptionAttributedString(text))
                .font(.subheadline)
                .lineLimit(isDescriptionExpanded ? nil : 3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
                .onTapGesture { isDescriptionExpanded.toggle() }
                .accessibilityHint(isDescriptionExpanded ? "Collapse description" : "Expand description")
                .accessibilityIdentifier(AccessibilityID.Watch.description)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                // smarttube://seek/<seconds> links from timestamps seek the player.
                .environment(
                    \.openURL,
                    OpenURLAction { url in
                        if url.scheme == "smarttube", url.host == "seek",
                            let seconds = TimeInterval(url.lastPathComponent)
                        {
                            vm.seek(to: seconds)
                            return .handled
                        }
                        return .systemAction
                    })
        }
    }

    // MARK: - Chapters

    @ViewBuilder private var chapters: some View {
        if !vm.chapters.isEmpty {
            sectionHeader("Chapters")
            VStack(spacing: 0) {
                ForEach(vm.chapters) { chapter in
                    Button {
                        vm.seek(to: chapter.startTime)
                    } label: {
                        HStack(spacing: 12) {
                            Text(formatDuration(chapter.startTime))
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Text(chapter.title)
                                .font(.subheadline)
                                .foregroundStyle(vm.currentChapter?.id == chapter.id ? .primary : .secondary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .accessibilityIdentifier(AccessibilityID.Watch.chapters)
        }
    }

    // MARK: - Up next

    @ViewBuilder private var upNext: some View {
        if !vm.relatedVideos.isEmpty {
            sectionHeader("Up next")
                .accessibilityIdentifier(AccessibilityID.Watch.upNext)
            ForEach(Array(vm.relatedVideos.enumerated()), id: \.element.id) { index, related in
                // No autoplay countdown: when a video ends, the first row is highlighted.
                VideoRow(video: related) { play(related) }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(index == 0 && vm.videoEnded ? Color.secondary.opacity(0.15) : .clear)
            }
        }
    }

    /// Loads in the same player so the cover (and PiP / AirPlay) stays up.
    private func play(_ related: Video) {
        CrashlyticsLogger.setIntendedVideo(id: related.id, title: related.title)
        vm.load(video: related)
    }

    // MARK: - Comments

    private var commentsRow: some View {
        Button {
            vm.comments.load(videoId: video.id)
            showComments = true
        } label: {
            HStack {
                Text("Comments")
                    .font(.headline.weight(.medium))
                Spacer()
                Image(systemName: AppSymbol.chevronRight)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(AccessibilityID.Watch.commentsRow)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.headline.weight(.medium))
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 4)
    }
}

// MARK: - CommentsSheet

private struct CommentsSheet: View {
    let controller: CommentsController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if controller.isLoading {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if controller.comments.isEmpty {
                    Text("No comments yet")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(controller.comments) { CommentRowView(comment: $0) }
                        .listStyle(.plain)
                }
            }
            .navigationTitle("Comments")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .accessibilityIdentifier(AccessibilityID.Watch.commentsSheet)
    }
}

// MARK: - Description links

/// Links URLs and turns MM:SS / HH:MM:SS spans into smarttube://seek/<seconds> links.
func descriptionAttributedString(_ string: String) -> AttributedString {
    var attributed = AttributedString(string)
    if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
        let matches = detector.matches(in: string, range: NSRange(location: 0, length: (string as NSString).length))
        for match in matches {
            guard let range = Range(match.range, in: string), let url = match.url,
                let attrRange = Range(range, in: attributed)
            else { continue }
            attributed[attrRange].link = url
        }
    }
    // URLs take precedence over timestamps.
    for (range, seconds) in findTimestamps(in: string) {
        guard let attrRange = Range(range, in: attributed), attributed[attrRange].link == nil else { continue }
        attributed[attrRange].link = URL(string: "smarttube://seek/\(Int(seconds))")
    }
    return attributed
}
