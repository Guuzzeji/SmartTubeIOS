import SmartTubeIOSCore
import SwiftUI

// MARK: - WatchView
//
// The watch page, presented in the full-screen player cover (PlayerStateStore
// .watchPage + landscapePlayerCover). Portrait: the 16:9 PlayerView pinned at the top
// and the video's info below it. Landscape (rotating, or the full screen button):
// the same PlayerView instance fills the screen.
//
// There is no minimize button: pulling the player down shrinks it, under the finger, into
// a floating player in a bottom corner (or the audio bar on the tab bar) while the page fades and
// shows the app behind it. Opening it from the floating player plays that backwards.

struct WatchView: View {
    let video: Video

    @Environment(PlayerStateStore.self) private var playerState
    @Environment(SettingsStore.self) private var store
    @Environment(\.innerTubeAPI) private var api
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @AppStorage("miniPlayer.width") private var miniWidth = MiniPlayerLayout.defaultWidth
    @AppStorage("miniPlayer.corner") private var miniCorner: MiniPlayerLayout.Corner = .bottomTrailing
    /// 0: the full page. 1: the player sits exactly where the minimized one appears.
    @State private var pull: CGFloat
    @State private var isMinimizing = false
    /// Where the user had put the floating player this page opened from. Dropped as soon as the
    /// page is pulled: minimizing goes to the bottom corner.
    @State private var opensFrom: CGPoint?
    /// Read once in `init`, which the cover's presenter calls outside any SwiftUI update.
    /// UIKit lays the page out to answer; asked from `body`, that is a dependency cycle, after
    /// which SwiftUI stops updating the page. Only the portrait insets are used.
    private let windowInsets = EdgeInsets.window

    init(video: Video, startsMinimized: Bool = false, opensFrom: CGPoint? = nil) {
        self.video = video
        _pull = State(initialValue: startsMinimized ? 1 : 0)
        _opensFrom = State(initialValue: opensFrom)
    }

    var body: some View {
        // The size class flips with the rotation; comparing geo.size lagged behind
        // it and left the portrait status strip above the full screen player.
        let isLandscape = verticalSizeClass == .compact
        let pull = isLandscape ? 0 : self.pull
        // The whole page ignores the safe area and places things itself. Switching
        // ignoresSafeArea edges on rotation kept the portrait top inset in landscape,
        // which pushed the full screen player down 62pt.
        GeometryReader { geo in
            // The hosting controller can report a zero top inset; the window's is reliable.
            let topInset = max(geo.safeAreaInsets.top, windowInsets.top)
            let player = CGRect(x: 0, y: topInset, width: geo.size.width, height: geo.size.width * 9 / 16)
            let corner = minimizedFrame(in: geo.size, topInset: topInset, bottomInset: windowInsets.bottom)
            let target =
                opensFrom.map { corner.offsetBy(dx: $0.x - corner.minX, dy: $0.y + topInset - corner.minY) } ?? corner
            let scale = 1 + (target.width / player.width - 1) * pull
            // One VStack in both orientations keeps PlayerView's identity (and its
            // state, such as the full screen lock) across rotation.
            // Nothing is inserted or removed on rotation, only resized: a view removed
            // during the rotation animation lingered (the strip stayed above the full
            // screen player).
            VStack(spacing: 0) {
                // Black status bar strip (white status text); the player starts below it.
                Color.black.frame(height: isLandscape ? 0 : topInset)
                    .opacity(1 - pull)
                PlayerView(video: video, api: api)
                    .frame(height: isLandscape ? geo.size.height : player.height)
                    .clipShape(PulledCorners(pull: pull, radius: MiniPlayerLayout.cornerRadius / scale))
                    .scaleEffect(scale, anchor: .topLeading)
                    .offset(x: (target.minX - player.minX) * pull, y: (target.minY - player.minY) * pull)
                    // The audio bar has its own artwork; the player dissolves into it.
                    .opacity(playerState.vm.isAudioOnlyMode ? min(1, (1 - pull) * 4) : 1)
                    .gesture(
                        PullDownGesture(
                            isEnabled: !playerState.vm.isScrubbing && !isMinimizing,
                            onChanged: { follow($0 / (corner.midY - player.midY)) },
                            onEnded: { release(translation: $0, velocity: $1) })
                    )
                    .zIndex(1)
                // Up next loads in place, so the page follows the view model, not the cover's video.
                WatchInfoView(
                    video: playerState.vm.playerInfo?.video ?? playerState.vm.currentVideo ?? video,
                    onMinimize: minimize
                )
                .safeAreaPadding(.bottom, geo.safeAreaInsets.bottom)
                .frame(height: isLandscape ? 0 : nil)
                .opacity(isLandscape ? 0 : max(0, 1 - pull * 1.5))
                .offset(y: pull * geo.size.height / 4)
                .allowsHitTesting(pull == 0)
                .accessibilityHidden(isLandscape)
            }
        }
        .ignoresSafeArea()
        .background(Color(.systemBackground).opacity(1 - pull))
        // The cover itself is clear, to show the app while pulling. This keeps the corners
        // black while the window rotates.
        .background(RestingBackdrop(pull: pull, isAtRest: playerState.isWatchPageAtRest).fill(.black))
        .onAppear {
            playerState.didExpand()
            withAnimation(AppMotion.settle) { self.pull = 0 }
        }
        // VoiceOver's two-finger scrub.
        .accessibilityAction(.escape, minimize)
        // Visible on the portrait watch page; hidden in full screen.
        .statusBarHidden(verticalSizeClass == .compact)
        // As a container; without this the identifier replaces every child's
        // (player.titleLabel, …).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Watch.page)
    }
}

// MARK: - Pulling the player down

extension WatchView {
    /// Where the minimized player will be, in this page's coordinates (the whole screen).
    private func minimizedFrame(in screen: CGSize, topInset: CGFloat, bottomInset: CGFloat) -> CGRect {
        if playerState.vm.isAudioOnlyMode {
            // The artwork in the tab bar's accessory.
            return CGRect(x: 33, y: screen.height - bottomInset - 97, width: 56, height: 32)
        }
        let safeArea = CGSize(width: screen.width, height: screen.height - topInset - bottomInset)
        return MiniPlayerLayout.frame(corner: miniCorner, width: miniWidth, in: safeArea)
            .offsetBy(dx: 0, dy: topInset)
    }

    private func follow(_ progress: CGFloat) {
        // Full screen has nothing to shrink into; it only reacts to the release.
        guard !OrientationManager.shared.isFullScreen else { return }
        if playerState.vm.controlsVisible { playerState.vm.toggleControls() }
        opensFrom = nil
        // Lets the spring on release start at the finger's speed.
        var transaction = Transaction()
        transaction.tracksVelocity = true
        withTransaction(transaction) { pull = min(max(progress, 0), 1) }
    }

    private func release(translation: CGFloat, velocity: CGFloat) {
        if OrientationManager.shared.isFullScreen {
            if translation > 50 { OrientationManager.shared.toggleFullScreen() }
        } else if velocity > 900 || (pull > 0.35 && velocity > -300) {
            minimize()
        } else {
            withAnimation(AppMotion.settle) { pull = 0 }
        }
    }

    private func minimize() {
        guard !isMinimizing else { return }
        guard store.settings.miniPlayerEnabled else { return playerState.stop() }
        isMinimizing = true
        opensFrom = nil
        withAnimation(AppMotion.settle, completionCriteria: .removed) {
            pull = 1
        } completion: {
            playerState.minimize()
        }
    }
}

/// Rounds the player's corners as it shrinks. At rest it does not clip at all: the
/// timeline's thumb hangs over the player's bottom edge.
private struct PulledCorners: Shape {
    var pull: CGFloat
    var radius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(pull, radius) }
        set { (pull, radius) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        guard pull > 0 else { return Path(rect.insetBy(dx: -100, dy: -100)) }
        return Path(roundedRect: rect, cornerRadius: radius * min(pull * 4, 1), style: .continuous)
    }
}

/// Covers more than the screen while the page is at rest. While the cover slides in or out it
/// covers only the page, and while the page is pulled nothing: the app shows around it.
private struct RestingBackdrop: Shape {
    var pull: CGFloat
    let isAtRest: Bool

    var animatableData: CGFloat {
        get { pull }
        set { pull = newValue }
    }

    func path(in rect: CGRect) -> Path {
        pull > 0.001 ? Path() : Path(isAtRest ? rect.insetBy(dx: -1000, dy: -1000) : rect)
    }
}

/// A downward pan. UIKit's recognizer, because it cancels the touch of a button or the
/// player's own gestures once it begins, and reports movement in the window: the view it
/// is on moves with the finger.
private struct PullDownGesture: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let onChanged: (CGFloat) -> Void
    let onEnded: (_ translation: CGFloat, _ velocity: CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        context.coordinator.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let window = pan.view?.window
        switch pan.state {
        case .changed: onChanged(pan.translation(in: window).y)
        case .ended: onEnded(pan.translation(in: window).y, pan.velocity(in: window).y)
        case .cancelled, .failed: onEnded(0, 0)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isEnabled = true

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard isEnabled, let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view?.window)
            return velocity.y > abs(velocity.x)
        }
    }
}

// MARK: - WatchInfoView

/// Everything below the player: title (opens the description sheet), channel,
/// action chips, chapters and comments cards (each opens a sheet) and Up next.
private struct WatchInfoView: View {
    let video: Video
    let onMinimize: () -> Void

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
        onMinimize()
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
                    if store.settings.pipEnabled, playerState.allowsPiP, let pip = playerState.pipController {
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
                    .onAppear { vm.loadMoreRelatedIfNeeded(lastVideo: related) }
            }
            if vm.isLoadingMoreRelated {
                VideoCardSkeleton().shimmer()
            }
        }
    }

    /// Loads in the same player so the cover (and PiP / AirPlay) stays up.
    private func play(_ related: Video) {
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
