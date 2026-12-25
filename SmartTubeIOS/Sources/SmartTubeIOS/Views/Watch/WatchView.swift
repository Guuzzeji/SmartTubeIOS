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
                // Up next loads in place, so the page follows the view model, not the cover's video.
                WatchInfoView(video: playerState.vm.playerInfo?.video ?? playerState.vm.currentVideo ?? video)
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
        // As a container; without this the identifier replaces every child's
        // (player.backButton, player.titleLabel, …).
        .accessibilityElement(children: .contain)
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
    @State private var alert: DownloadAlertItem?
    @State private var toast: String?
    @State private var channelAvatarURL: URL?
    @State private var votes: ReturnYouTubeDislike.Votes?
    @State private var scrollPosition = ScrollPosition(edge: .top)

    private var vm: PlaybackViewModel { playerState.vm }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                titleBlock
                channelRow
                actionChips
                upNext
                    .animation(AppMotion.reveal, value: vm.relatedVideos.isEmpty)
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollPosition($scrollPosition)
        // Back to the top whenever another video loads in place. Not `.id(video.id)`:
        // the rebuilt scroll view in the cover kept drawing the old video's page.
        .onChange(of: video.id) { scrollPosition.scrollTo(edge: .top) }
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
                mode: .copy, video: video, sourcePlaylistId: nil, api: api,
                onFinished: { result in
                    switch result {
                    case .success(let playlist): toast = "Added to \(playlist.title)"
                    case .failure(let error):
                        alert = DownloadAlertItem(title: "Can't add to playlist", message: error.localizedDescription)
                    }
                })
        }
        .alert(item: $alert) { item in
            Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text("OK")))
        }
        .toast(message: $toast)
        .task(id: video.channelId) {
            channelAvatarURL = video.channelAvatarURL
            guard video.channelAvatarURL == nil, let channelId = video.channelId, !channelId.isEmpty else { return }
            if let url = try? await api.fetchChannelThumbnailURL(channelId: channelId) {
                channelAvatarURL = url
            }
        }
        // After the stream loads: comments would otherwise race the player for bandwidth.
        .task(id: vm.isLoading ? nil : video.id) {
            if !vm.isLoading, !video.isLive { vm.comments.load(videoId: video.id) }
        }
        // The countdown waits while the user reads.
        .onChange(of: showDescription || showComments, initial: true) { vm.isAutoplayHeld = $1 }
        .task(id: video.id) {
            votes = nil
            votes = await ReturnYouTubeDislike.votes(videoId: video.id)
        }
    }

    // MARK: - Title and stats

    /// A deep link carries only the id as its title; once the load failed nothing better
    /// will arrive, so say so instead of showing the raw id (QA-069).
    private var displayTitle: String {
        vm.error != nil && vm.playerInfo == nil && video.title == video.id ? "Video unavailable" : video.title
    }

    private var titleBlock: some View {
        Button {
            showDescription = true
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                // Two lines, then "…"; "more" opens the full title.
                Text(displayTitle)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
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
                SubscribeButton(
                    channelId: channelId, title: video.channelTitle, thumbnailURL: channelAvatarURL
                )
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

    /// Glass capsules for the video's actions, then icon-only glass circles for the
    /// player options (they live here, not on the inline player).
    private var actionChips: some View {
        let favorites = LocalFavoritesStore.shared
        let isFavorite = favorites.contains(video.id)
        return ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    // Counts from Return YouTube Dislike; rating needs an account.
                    Group {
                        Button {
                            vm.like()
                        } label: {
                            chip(
                                count(votes?.likes) ?? "Like",
                                vm.likeStatus == .like ? AppSymbol.thumbsUpFilled : AppSymbol.thumbsUp)
                        }
                        .accessibilityLabel("Like")
                        .accessibilityValue(count(votes?.likes) ?? "")
                        .accessibilityAddTraits(vm.likeStatus == .like ? .isSelected : [])
                        Button {
                            vm.dislike()
                        } label: {
                            chip(
                                count(votes?.dislikes) ?? "Dislike",
                                vm.likeStatus == .dislike ? AppSymbol.thumbsDownFilled : AppSymbol.thumbsDown)
                        }
                        .accessibilityLabel("Dislike")
                        .accessibilityValue(count(votes?.dislikes) ?? "")
                        .accessibilityAddTraits(vm.likeStatus == .dislike ? .isSelected : [])
                    }
                    .disabled(!auth.isSignedIn)
                    // Live streams have a chat, not comments.
                    if !video.isLive {
                        Button {
                            vm.comments.load(videoId: video.id)
                            showComments = true
                        } label: {
                            chip("Comments", AppSymbol.comments)
                        }
                        .accessibilityIdentifier(AccessibilityID.Watch.commentsRow)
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
                    if !vm.chapters.isEmpty {
                        // The current chapter; tap for the full list.
                        Button {
                            showChapters = true
                        } label: {
                            chip((vm.currentChapter ?? vm.chapters[0]).title, AppSymbol.chapters)
                                .frame(maxWidth: 200)
                        }
                        .accessibilityIdentifier(AccessibilityID.Watch.chapters)
                    }
                    if auth.isSignedIn {
                        Button {
                            showPlaylistPicker = true
                        } label: {
                            chip("Save", AppSymbol.addToPlaylist)
                        }
                        .accessibilityIdentifier(AccessibilityID.Watch.playlistButton)
                    }
                    if !vm.availableCaptions.isEmpty {
                        Menu {
                            CaptionsMenuContent(vm: vm)
                        } label: {
                            iconChip(vm.selectedCaption == nil ? AppSymbol.captions : AppSymbol.captionsOn)
                        }
                        .accessibilityLabel("Captions")
                        .accessibilityValue(vm.selectedCaption?.name ?? "Off")
                        .accessibilityAddTraits(vm.selectedCaption == nil ? [] : .isSelected)
                        .accessibilityIdentifier(AccessibilityID.Player.captionsMenu)
                    }
                    Menu {
                        PlaybackOptionsMenuContent(vm: vm)
                    } label: {
                        iconChip(AppSymbol.playbackOptions)
                    }
                    // Warm every quality tier while the menu is up so a pick switches quickly.
                    .simultaneousGesture(TapGesture().onEnded { Task { await vm.prefetchAllQualityTracks() } })
                    .accessibilityLabel("Speed and quality")
                    .accessibilityIdentifier("player.moreButton")
                    if store.settings.pipEnabled, let pip = playerState.pipController {
                        Button {
                            if playerState.isPiPActive {
                                pip.stopPictureInPicture()
                            } else {
                                pip.startPictureInPicture()
                            }
                        } label: {
                            iconChip(playerState.isPiPActive ? AppSymbol.pipExit : AppSymbol.pipEnter)
                        }
                        .accessibilityLabel("Picture in Picture")
                        .accessibilityIdentifier("player.pipButton")
                    }
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .tint(.primary)
                .padding(.horizontal, 16)
                // Room for the glass shadow, which the scroll view would clip.
                .padding(.vertical, 4)
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    /// "12K", or nil before the counts load.
    private func count(_ value: Int?) -> String? {
        value?.formatted(.number.notation(.compactName))
    }

    private func chip(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .lineLimit(1)
            .font(.subheadline.weight(.medium))
            .frame(height: 28)
    }

    /// Same height as `chip`, square, so the row reads as one line of glass.
    private func iconChip(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.subheadline.weight(.medium))
            .frame(width: 20, height: 28)
    }

    // MARK: - Up next

    @ViewBuilder private var upNext: some View {
        if vm.error != nil, vm.playerInfo == nil {
            // Nothing below the player will load; say so instead of shimmering forever (QA-042).
            FeedEmptyState(
                content: .init(
                    title: "Can't load this video", text: vm.error?.localizedDescription ?? "",
                    symbol: AppSymbol.warning),
                retry: { vm.retryLoad() }
            )
            // Inside the page's scroll view, so give the (scrolling) empty state a height.
            .frame(height: 320)
        } else if vm.relatedVideos.isEmpty {
            // ponytail: also shows if a video has no related videos at all (rare); add a
            // loaded flag to PlaybackViewModel if that shows up.
            VStack(spacing: 32) {
                ForEach(0..<3, id: \.self) { _ in VideoCardSkeleton() }
            }
            .shimmer()
            .accessibilityElement()
            .accessibilityLabel("Loading")
            .transition(.blurReplace)
        } else {
            upNextHeader
            ForEach(Array(vm.relatedVideos.enumerated()), id: \.element.id) { index, related in
                // No autoplay countdown: when a video ends, the first card is highlighted,
                // with the card's 16 pt side margin on every side.
                let highlighted = index == 0 && vm.videoEnded
                VideoRow(video: related, style: .card) { play(related) }
                    .padding(.vertical, highlighted ? 16 : 0)
                    .background(highlighted ? Color(.secondarySystemFill) : .clear)
                    // With the stack's 16, the 32 pt card gap of the feeds.
                    .padding(.bottom, 16)
            }
        }
    }

    /// Loads in the same player so the cover (and PiP / AirPlay) stays up.
    private func play(_ related: Video) {
        CrashlyticsLogger.setIntendedVideo(id: related.id, title: related.title)
        vm.load(video: related)
    }

    /// "Up next" with the autoplay switch, as on YouTube's watch page.
    private var upNextHeader: some View {
        @Bindable var store = store
        return HStack {
            Text("Up next")
                .font(.headline.weight(.semibold))
                .accessibilityIdentifier(AccessibilityID.Watch.upNext)
            Spacer()
            Toggle("Autoplay", isOn: $store.settings.autoplayEnabled)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize()
                .accessibilityIdentifier(AccessibilityID.Watch.autoplayToggle)
        }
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
            CommentsListView(controller: controller)
                .navigationTitle("Comments")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        // Opaque: at the medium detent the glass sheet let the page bleed through the text.
        .presentationBackground(Color(.systemBackground))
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
