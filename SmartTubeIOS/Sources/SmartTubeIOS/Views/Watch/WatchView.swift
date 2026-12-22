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
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        // The whole page ignores the safe area and places things itself. Switching
        // ignoresSafeArea edges on rotation kept the portrait top inset in landscape,
        // which pushed the full screen player down 62pt.
        GeometryReader { geo in
            // The size class flips with the rotation; comparing geo.size lagged behind
            // it and left the portrait status strip above the full screen player.
            let isLandscape = verticalSizeClass == .compact
            // The hosting controller can report a zero top inset; the window's is reliable.
            let topInset = max(geo.safeAreaInsets.top, Self.windowTopInset)
            // One VStack in both orientations keeps PlayerView's identity (and its
            // state, such as the full screen lock) across rotation.
            // Nothing is inserted or removed on rotation, only resized: a view removed
            // during the rotation animation lingered (the strip stayed above the full
            // screen player).
            VStack(spacing: 0) {
                // Black status bar strip (white status text); the player starts below it.
                Color.black.frame(height: isLandscape ? 0 : topInset)
                PlayerView(video: video, api: api)
                    .frame(height: isLandscape ? geo.size.height : geo.size.width * 9 / 16)
                WatchInfoView(video: playerState.vm.playerInfo?.video ?? video)
                    .safeAreaPadding(.bottom, geo.safeAreaInsets.bottom)
                    .frame(height: isLandscape ? 0 : nil)
                    .opacity(isLandscape ? 0 : 1)
                    .accessibilityHidden(isLandscape)
            }
        }
        .ignoresSafeArea()
        .background(Color(.systemBackground))
        // Visible on the portrait watch page; hidden in full screen.
        .statusBarHidden(verticalSizeClass == .compact)
        .accessibilityIdentifier(AccessibilityID.Watch.page)
    }

    private static var windowTopInset: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.safeAreaInsets.top ?? 0
    }
}

// MARK: - WatchInfoView

/// Everything below the player: title (opens the description sheet), channel,
/// action chips, chapters and comments cards (each opens a sheet) and Up next.
private struct WatchInfoView: View {
    let video: Video

    @Environment(PlayerStateStore.self) private var playerState
    @Environment(AuthService.self) private var auth
    @Environment(SettingsStore.self) private var store
    @Environment(\.innerTubeAPI) private var api
    @State private var showDescription = false
    @State private var showComments = false
    @State private var showChapters = false
    @State private var showPlaylistPicker = false
    @State private var channelAvatarURL: URL?

    private var vm: PlaybackViewModel { playerState.vm }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                titleBlock
                channelRow
                actionChips
                chapters
                commentsCard
                upNext
            }
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        // Back to the top whenever another video loads in place.
        .id(video.id)
        .sheet(isPresented: $showDescription) {
            DescriptionSheet(video: video, chapters: vm.chapters) { seconds in
                vm.seek(to: seconds)
                showDescription = false
            }
        }
        .sheet(isPresented: $showChapters) {
            ChaptersSheet(chapters: vm.chapters, current: vm.currentChapter) { seconds in
                vm.seek(to: seconds)
                showChapters = false
            }
        }
        .sheet(isPresented: $showComments) {
            CommentsSheet(controller: vm.comments)
        }
        .sheet(isPresented: $showPlaylistPicker) {
            PlaylistPickerSheet(
                mode: .copy, video: video, sourcePlaylistId: nil, api: api, onFinished: { _ in })
        }
        .task(id: video.channelId) {
            channelAvatarURL = video.channelAvatarURL
            guard let channelId = video.channelId, !channelId.isEmpty else { return }
            if let url = try? await api.fetchChannel(channelId: channelId).channel.thumbnailURL {
                channelAvatarURL = url
            }
        }
        .task(id: video.id) { vm.comments.load(videoId: video.id) }
    }

    // MARK: - Title and stats

    private var titleBlock: some View {
        Button {
            showDescription = true
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(video.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .accessibilityIdentifier(AccessibilityID.Watch.title)
                HStack(spacing: 4) {
                    let stats = [video.formattedViewCount, video.ageText() ?? ""].filter { !$0.isEmpty }
                    if !stats.isEmpty {
                        Text(stats.joined(separator: " · "))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier(AccessibilityID.Watch.stats)
                    }
                    Text("more")
                        .foregroundStyle(.primary)
                        .fontWeight(.medium)
                }
                .font(.footnote)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .accessibilityHint("Shows the description")
        .accessibilityIdentifier(AccessibilityID.Watch.description)
    }

    // MARK: - Channel

    private var channelRow: some View {
        HStack(spacing: 12) {
            Button {
                openChannel()
            } label: {
                HStack(spacing: 12) {
                    AvatarImage(url: channelAvatarURL, name: video.channelTitle, size: 40)
                    Text(video.channelTitle)
                        .font(.subheadline.weight(.semibold))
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
    }

    /// Minimizes first so the tab's stack, not the cover, shows the channel.
    private func openChannel() {
        guard let channelId = video.channelId, !channelId.isEmpty else { return }
        playerState.minimize()
        NotificationCenter.default.post(
            name: .openChannel, object: nil,
            userInfo: ["channelId": channelId, "channelTitle": video.channelTitle])
    }

    // MARK: - Action chips

    private var actionChips: some View {
        let favorites = LocalFavoritesStore.shared
        let isFavorite = favorites.contains(video.id)
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if auth.isSignedIn {
                    Button {
                        vm.like()
                    } label: {
                        chip("Like", vm.likeStatus == .like ? AppSymbol.thumbsUpFilled : AppSymbol.thumbsUp)
                    }
                    Button {
                        vm.dislike()
                    } label: {
                        chip(
                            "Dislike",
                            vm.likeStatus == .dislike ? AppSymbol.thumbsDownFilled : AppSymbol.thumbsDown)
                    }
                }
                Button {
                    favorites.toggle(video)
                } label: {
                    chip(
                        isFavorite ? "Favorited" : "Favorite",
                        isFavorite ? AppSymbol.favoriteFilled : AppSymbol.favorite)
                }
                .accessibilityIdentifier(AccessibilityID.Watch.favoriteButton)
                if let url = video.shareURL {
                    ShareLink(item: url) {
                        chip("Share", AppSymbol.share)
                    }
                    .accessibilityIdentifier(AccessibilityID.Watch.shareButton)
                }
                if auth.isSignedIn {
                    Button {
                        showPlaylistPicker = true
                    } label: {
                        chip("Save", AppSymbol.addToPlaylist)
                    }
                    .accessibilityIdentifier(AccessibilityID.Watch.playlistButton)
                }
                // Player options live here, not on the inline player.
                if !vm.availableCaptions.isEmpty {
                    Menu {
                        CaptionsMenuContent(vm: vm)
                    } label: {
                        chip("Captions", vm.selectedCaption == nil ? AppSymbol.captions : AppSymbol.captionsOn)
                    }
                    .accessibilityIdentifier(AccessibilityID.Player.captionsMenu)
                }
                Menu {
                    PlaybackOptionsMenuContent(vm: vm)
                } label: {
                    chip("Speed & quality", AppSymbol.playbackOptions)
                }
                // Warm every quality tier while the menu is up so a pick switches quickly.
                .simultaneousGesture(TapGesture().onEnded { Task { await vm.prefetchAllQualityTracks() } })
                .accessibilityIdentifier("player.moreButton")
                if store.settings.pipEnabled, let pip = playerState.pipController {
                    Button {
                        if playerState.isPiPActive { pip.stopPictureInPicture() } else { pip.startPictureInPicture() }
                    } label: {
                        chip("Picture in Picture", playerState.isPiPActive ? AppSymbol.pipExit : AppSymbol.pipEnter)
                    }
                    .accessibilityIdentifier("player.pipButton")
                }
            }
            .menuStyle(.button)
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(.primary)
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
    }

    private func chip(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.subheadline.weight(.medium))
    }

    // MARK: - Chapters

    /// One collapsed row like Comments: the current chapter, tap for the full list.
    @ViewBuilder private var chapters: some View {
        if !vm.chapters.isEmpty {
            Button {
                showChapters = true
            } label: {
                // One line: "Chapter 3 · 7:02 · End-to-end action".
                let current = vm.currentChapter ?? vm.chapters[0]
                let number = (vm.chapters.firstIndex { $0.id == current.id } ?? 0) + 1
                HStack(spacing: 6) {
                    Text("Chapter \(number)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("· \(formatDuration(current.startTime)) ·")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text(current.title)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: AppSymbol.chevronRight)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.tertiary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.quaternarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .accessibilityIdentifier(AccessibilityID.Watch.chapters)
        }
    }

    // MARK: - Comments

    private var commentsCard: some View {
        Button {
            vm.comments.load(videoId: video.id)
            showComments = true
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Comments")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: AppSymbol.chevronRight)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.tertiary)
                }
                if let first = vm.comments.comments.first {
                    HStack(alignment: .top, spacing: 8) {
                        AvatarImage(url: first.authorAvatarURL, name: first.author, size: 24)
                        Text(first.text)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                } else {
                    Text(vm.comments.isLoading ? "Loading" : "Tap to read comments")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.quaternarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .accessibilityIdentifier(AccessibilityID.Watch.commentsRow)
    }

    // MARK: - Up next

    @ViewBuilder private var upNext: some View {
        if !vm.relatedVideos.isEmpty {
            sectionHeader("Up next")
                .accessibilityIdentifier(AccessibilityID.Watch.upNext)
            ForEach(Array(vm.relatedVideos.enumerated()), id: \.element.id) { index, related in
                // No autoplay countdown: when a video ends, the first card is highlighted.
                VideoRow(video: related, style: .card) { play(related) }
                    .padding(index == 0 && vm.videoEnded ? 8 : 0)
                    .background(
                        index == 0 && vm.videoEnded ? Color(.secondarySystemFill) : .clear,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
        }
    }

    /// Loads in the same player so the cover (and PiP / AirPlay) stays up.
    private func play(_ related: Video) {
        CrashlyticsLogger.setIntendedVideo(id: related.id, title: related.title)
        vm.load(video: related)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.headline.weight(.semibold))
            .padding(.horizontal, 16)
    }
}

// MARK: - ChaptersSheet

/// Every chapter; the current one is marked. Picking one seeks there.
private struct ChaptersSheet: View {
    let chapters: [Chapter]
    let current: Chapter?
    let onSeek: (TimeInterval) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(chapters) { chapter in
                Button {
                    onSeek(chapter.startTime)
                } label: {
                    HStack(spacing: 12) {
                        Text(formatDuration(chapter.startTime))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(chapter.id == current?.id ? Color.red : .secondary)
                            .frame(minWidth: 44, alignment: .leading)
                        Text(chapter.title)
                            .font(.subheadline.weight(chapter.id == current?.id ? .semibold : .regular))
                            .foregroundStyle(.primary)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
            .navigationTitle("Chapters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - DescriptionSheet

/// Full title, stats, linked description and chapter list.
private struct DescriptionSheet: View {
    let video: Video
    let chapters: [Chapter]
    let onSeek: (TimeInterval) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(video.title)
                        .font(.title3.weight(.semibold))
                    let stats = [video.formattedViewCount, video.ageText() ?? ""].filter { !$0.isEmpty }
                    if !stats.isEmpty {
                        Text(stats.joined(separator: " · "))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if let text = video.description, !text.isEmpty {
                        Text(descriptionAttributedString(text))
                            .font(.subheadline)
                            .textSelection(.enabled)
                    }
                    if !chapters.isEmpty {
                        Text("Chapters")
                            .font(.headline.weight(.semibold))
                        ForEach(chapters) { chapter in
                            Button {
                                onSeek(chapter.startTime)
                            } label: {
                                HStack(spacing: 12) {
                                    Text(formatDuration(chapter.startTime))
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Text(chapter.title)
                                        .font(.subheadline)
                                        .foregroundStyle(.primary)
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("Description")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            // smarttube://seek/<seconds> links from timestamps seek the player.
            .environment(
                \.openURL,
                OpenURLAction { url in
                    if url.scheme == "smarttube", url.host == "seek",
                        let seconds = TimeInterval(url.lastPathComponent)
                    {
                        onSeek(seconds)
                        return .handled
                    }
                    return .systemAction
                })
        }
        .presentationDetents([.medium, .large])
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
