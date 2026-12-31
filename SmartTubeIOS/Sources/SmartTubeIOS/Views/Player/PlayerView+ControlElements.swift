import AVFoundation
import AVKit
import SmartTubeIOSCore
import SwiftUI
import UIKit

private let controlsLog = AppLogger(category: "Player")

// MARK: - PlayerControlsOverlay
//
// Dedicated view for the interactive transport controls overlaid on the player.
// Extracted from PlayerView.body to reduce the compiled function size and
// the Swift generic type tree depth in __swift5_typeref.

struct PlayerControlsOverlay: View {
    let size: CGSize
    let safeAreaInsets: EdgeInsets
    /// Double-tap on the scrim, x from 0 to 1: seeks at the edges (the same handler as
    /// with the controls hidden).
    let onDoubleTap: (CGFloat) -> Void
    @Environment(PlayerStateStore.self) private var playerState
    var vm: PlaybackViewModel { playerState.vm }
    @Environment(SettingsStore.self) var store

    private var isFullScreen: Bool { OrientationManager.shared.isFullScreen }

    /// Clear glass tinted black: dark on every frame. Regular glass flips to its light
    /// look on bright video, and untinted clear glass takes on the frame's colors.
    static let glass = Glass.clear.tint(.black.opacity(0.55)).interactive()

    var body: some View {
        ZStack {
            // Flat scrim (no gradient) so white glyphs stay legible; tapping it hides the controls.
            Color.black.opacity(0.3)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { location in
                    onDoubleTap(location.x / max(size.width, 1))
                }
                .onTapGesture {
                    controlsLog.notice("[controls] scrim tap — controlsVisible=\(vm.controlsVisible)")
                    vm.toggleControls()
                }
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                // While scrubbing, the scrub time takes the transport's place.
                if vm.isScrubbing {
                    scrubTimeLabel
                } else {
                    transport
                }
                Spacer(minLength: 0)
                bottomBar
            }
            .padding(.top, max(safeAreaInsets.top, 8))
            // Inline, the timeline sits on the player's bottom edge.
            .padding(.bottom, isFullScreen ? max(safeAreaInsets.bottom, 8) : 0)
            .padding(.leading, safeAreaInsets.leading + 12)
            .padding(.trailing, safeAreaInsets.trailing + 12)
        }
        .foregroundStyle(.white)
    }

    // MARK: - Top: Done (inline only); captions, More (full screen only); AirPlay, full screen

    private var topBar: some View {
        HStack(spacing: 8) {
            if !isFullScreen {
                Button {
                    if store.settings.miniPlayerEnabled { playerState.minimize() } else { playerState.stop() }
                } label: {
                    glassIcon(AppSymbol.chevronDown)
                }
                .accessibilityLabel("Done")
                .accessibilityIdentifier(AccessibilityID.Player.backButton)
            }
            Spacer()
            // Inline, captions and the options live on the watch page below the player.
            if isFullScreen {
                HStack(spacing: 0) {
                    if !vm.availableCaptions.isEmpty {
                        PlayerCaptionsMenu(vm: vm)
                    }
                    PlayerOptionsMenu(vm: vm)
                }
                .glassEffect(Self.glass, in: .capsule)
            }
            AirPlayRoutePickerView()
                .frame(width: 40, height: 40)
                .glassEffect(Self.glass, in: .circle)
                .accessibilityLabel("AirPlay")
            Button {
                OrientationManager.shared.toggleFullScreen()
            } label: {
                glassIcon(isFullScreen ? AppSymbol.exitFullScreen : AppSymbol.enterFullScreen)
            }
            .accessibilityLabel(isFullScreen ? "Exit full screen" : "Full screen")
            .accessibilityIdentifier("player.landscapeLockButton")
        }
        .buttonStyle(.plain)
    }

    /// Centered while scrubbing: the chapter under the thumb and the scrub time.
    private var scrubTimeLabel: some View {
        VStack(spacing: 4) {
            if let chapter = vm.chapters.last(where: { $0.startTime <= vm.scrubTime }) {
                Text(chapter.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
            }
            Text(formatDuration(vm.scrubTime))
                .font(.title.weight(.semibold).monospacedDigit())
                .contentTransition(.numericText())
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - Middle: back, play/pause, forward

    private var transport: some View {
        HStack(spacing: 20) {
            // No going back to the previous video from a live stream. Hidden, not removed,
            // so play/pause stays centred (QA-046).
            videoSkipButton(
                AppSymbol.previousVideo, label: "Previous video", isEnabled: vm.hasPrevious,
                id: "player.previousVideoButton"
            ) { vm.playPrevious() }
            .opacity(vm.isLive ? 0 : 1)
            .disabled(vm.isLive)
            .accessibilityHidden(vm.isLive)
            // Seeking is a double-tap on the player's edges; VoiceOver gets it as actions
            // on play/pause.
            playPauseButton
            videoSkipButton(
                AppSymbol.nextVideo, label: "Next video", isEnabled: vm.hasNext, id: "player.nextVideoButton"
            ) { vm.playNext() }
        }
        .buttonStyle(.plain)
        .disabled(vm.isLoading)
        .opacity(vm.isLoading ? 0.3 : 1)
    }

    // MARK: - Bottom: current time, timeline, duration

    private var bottomBar: some View {
        HStack(spacing: 4) {
            if vm.isLive {
                // Behind the live edge the left label counts how far; there is no total.
                if !vm.isAtLiveEdge {
                    Text("-" + formatDuration(vm.secondsBehindLive))
                }
                if vm.liveWindow != nil { progressBar } else { Spacer(minLength: 0) }
                liveButton
            } else {
                Text(formatDuration(vm.currentTime))
                    .accessibilityIdentifier("player.currentTimeLabel")
                progressBar
                Text(formatDuration(vm.duration))
                    .accessibilityIdentifier("player.durationLabel")
            }
        }
        .font(.caption.weight(.medium).monospacedDigit())
        // The side times step aside while scrubbing; the scrub time shows in the middle.
        .foregroundStyle(.white.opacity(vm.isScrubbing ? 0 : 1))
        .animation(AppMotion.standard, value: vm.isScrubbing)
    }

    /// Red dot at the live edge; behind it, a grey dot, and a tap jumps back to live.
    private var liveButton: some View {
        Button {
            vm.goLive()
        } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(vm.isAtLiveEdge ? Color.red : Color.white.opacity(0.5))
                    .frame(width: 8, height: 8)
                Text("Live")
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(vm.isAtLiveEdge ? "Live" : "Go to live")
        .accessibilityIdentifier(AccessibilityID.Player.liveButton)
    }

    // MARK: - Helpers

    private func glassIcon(_ symbol: String) -> some View {
        PlayerControlIcon(symbol: symbol).glassEffect(Self.glass, in: .circle)
    }
}

// MARK: - Full screen menus
//
// Each menu is its own view, not a property of the overlay: the overlay redraws on every
// playback tick (the time label), and a redraw rebuilt the open menu under the finger, so
// its rows did not react to taps.

private struct PlayerCaptionsMenu: View {
    let vm: PlaybackViewModel

    var body: some View {
        PlayerControlsMenu(vm: vm, symbol: AppSymbol.captions, choice: vm.selectedCaption?.id) {
            CaptionsMenuContent(vm: vm)
        }
        .accessibilityLabel("Captions")
        .accessibilityIdentifier(AccessibilityID.Player.captionsMenu)
    }
}

private struct PlayerOptionsMenu: View {
    let vm: PlaybackViewModel
    @Environment(SettingsStore.self) private var store
    @Environment(AuthService.self) private var auth

    var body: some View {
        PlayerControlsMenu(vm: vm, symbol: AppSymbol.more, choice: choices) {
            if auth.isSignedIn {
                rating
            }
            PlaybackOptionsMenuContent(vm: vm)
            if !vm.isAudioOnlyMode {
                fillScreenRow
            }
        }
        .accessibilityLabel("More")
        .accessibilityIdentifier("player.moreButton")
        // Warm every quality tier while the menu is up so a pick switches quickly.
        .simultaneousGesture(TapGesture().onEnded { Task { await vm.prefetchAllQualityTracks() } })
    }

    private var choices: [AnyHashable?] {
        [
            store.settings.playbackSpeed, store.settings.videoGravityMode, vm.isAudioOnlyMode,
            vm.selectedFormat?.id, vm.selectedAudioTrack?.id, vm.sleepTimerMinutes, vm.likeStatus,
        ]
    }

    private var rating: some View {
        Section {
            Button {
                vm.like()
            } label: {
                Label(vm.likeStatus == .like ? "Liked" : "Like", systemImage: AppSymbol.thumbsUp)
            }
            .accessibilityIdentifier(AccessibilityID.Player.likeRow)
            Button {
                vm.dislike()
            } label: {
                Label(vm.likeStatus == .dislike ? "Disliked" : "Dislike", systemImage: AppSymbol.thumbsDown)
            }
            .accessibilityIdentifier(AccessibilityID.Player.dislikeRow)
        }
    }

    /// Fill crops the video to the screen; off, it fits with black bars.
    private var fillScreenRow: some View {
        let isFill = store.settings.videoGravityMode == .fill
        return Button {
            store.settings.videoGravityMode = isFill ? .fit : .fill
        } label: {
            Label("Fill screen", systemImage: isFill ? AppSymbol.checkmark : AppSymbol.fillScreen)
        }
        .accessibilityAddTraits(isFill ? .isSelected : [])
        .accessibilityIdentifier(AccessibilityID.Player.fillScreenRow)
    }
}

/// A menu that keeps the controls up while it is open: hiding them removes its button,
/// which closes the menu.
private struct PlayerControlsMenu<Choice: Equatable, Content: View>: View {
    let vm: PlaybackViewModel
    let symbol: String
    /// Everything the rows can change. A change means the menu has closed.
    let choice: Choice
    @ViewBuilder let content: Content
    @State private var picks = 0

    var body: some View {
        Menu {
            Group { content }
                // SwiftUI sends this only the first time a menu opens, hence `.id(picks)`.
                .onAppear { vm.holdControlsForMenu() }
        } label: {
            PlayerControlIcon(symbol: symbol)
        }
        .id(picks)
        .onChange(of: choice) {
            picks += 1
            vm.showControls()
        }
    }
}

/// A 40pt tap target.
private struct PlayerControlIcon: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.body.weight(.medium))
            .frame(width: 40, height: 40)
            .contentShape(Rectangle())
    }
}

// MARK: - Control element views

extension PlayerControlsOverlay {

    // MARK: - Play / Pause

    var playPauseButton: some View {
        Button {
            vm.togglePlayPause()
        } label: {
            Image(systemName: vm.videoEnded ? AppSymbol.replay : (vm.isPlaying ? AppSymbol.pause : AppSymbol.play))
                .font(.title.weight(.medium))
                .frame(width: 64, height: 64)
                .glassEffect(Self.glass, in: .circle)
                .contentShape(.circle)
        }
        .accessibilityLabel(vm.videoEnded ? "Replay" : (vm.isPlaying ? "Pause" : "Play"))
        .accessibilityAction(named: "Back \(store.settings.seekBackSeconds) seconds") {
            vm.seekRelative(seconds: -Double(store.settings.seekBackSeconds))
        }
        .accessibilityAction(named: "Forward \(store.settings.seekForwardSeconds) seconds") {
            vm.seekRelative(seconds: Double(store.settings.seekForwardSeconds))
        }
        .accessibilityIdentifier("player.playPauseButton")
    }

    // MARK: - Previous / next video

    /// Smaller than the seek buttons, at the ends of the row; dimmed when there's nowhere to go.
    func videoSkipButton(
        _ symbol: String, label: String, isEnabled: Bool, id: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.callout.weight(.medium))
                .frame(width: 40, height: 40)
                .glassEffect(Self.glass, in: .circle)
                // Glass isn't hit-testable; without this only the glyph took taps.
                .contentShape(.circle)
        }
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    // MARK: - Progress bar

    var progressBar: some View {
        iosProgressBar
    }

    var iosProgressBar: some View {
        // The outer GeometryReader gives the drag gesture the bar's width.
        GeometryReader { geo in
            let hPad = Self.trackInset
            let trackW = max(geo.size.width - hPad * 2, 1)
            let time = vm.isScrubbing ? vm.scrubTime : vm.currentTime
            // Live streams scrub across the DVR window; videos from 0 to the duration.
            let range = vm.liveWindow ?? 0...max(vm.duration, 0)
            let span = range.upperBound - range.lowerBound
            let progress = span > 0 ? CGFloat((time - range.lowerBound) / span) : 0
            let thumbX = hPad + trackW * min(max(progress, 0), 1)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.3))
                    .frame(height: 4)
                    .padding(.horizontal, hPad)
                Capsule()
                    .fill(Color.red)
                    .frame(width: max(thumbX - hPad, 0), height: 4)
                    .padding(.leading, hPad)
                Circle()
                    .fill(Color.white)
                    .frame(width: vm.isScrubbing ? 16 : 12, height: vm.isScrubbing ? 16 : 12)
                    .position(x: thumbX, y: geo.size.height / 2)
            }
            .overlay(sponsorBlockMarkers)
            .overlay(chapterMarkers)
            .contentShape(Rectangle())
            // highPriorityGesture beats the chapter-marker tap areas and any parent gesture.
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let fraction = min(max((value.location.x - hPad) / trackW, 0), 1)
                        if !vm.isScrubbing { vm.beginScrubbing() }
                        vm.updateScrub(to: range.lowerBound + Double(fraction) * span)
                    }
                    .onEnded { _ in vm.commitScrub() }
            )
        }
        .frame(height: 28)
        .accessibilityIdentifier("player.progressBar")
    }

    /// Horizontal inset of the track inside the bar, so the thumb never clips.
    static let trackInset: CGFloat = 8

    // Chapter dots on the progress bar, one at each chapter start.
    // Each dot has a 24×44 pt transparent tap area so the user can tap to jump to it.
    var chapterMarkers: some View {
        GeometryReader { geo in
            let hPad = Self.trackInset
            let trackW = geo.size.width - hPad * 2
            ForEach(vm.chapters.filter { $0.startTime > 0 }) { chapter in
                let x = hPad + trackW * CGFloat(chapter.startTime / max(vm.duration, 1))
                ZStack {
                    // Invisible enlarged hit area
                    Color.clear
                        .frame(width: 24, height: 44)
                    Circle()
                        .fill(Color.white.opacity(0.9))
                        .frame(width: 6, height: 6)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    guard !vm.isScrubbing else { return }
                    vm.seek(to: chapter.startTime)
                }
                .position(x: x, y: geo.size.height / 2)
            }
        }
    }

    // SponsorBlock segment markers on the progress bar
    var sponsorBlockMarkers: some View {
        GeometryReader { geo in
            let hPad = Self.trackInset
            let trackW = geo.size.width - hPad * 2
            ForEach(vm.sponsorSegments) { seg in
                let x = hPad + trackW * CGFloat(seg.start / max(vm.duration, 1))
                let w = trackW * CGFloat((seg.end - seg.start) / max(vm.duration, 1))
                Rectangle()
                    .fill(seg.category.color.opacity(0.8))
                    .frame(width: max(w, 2), height: 4)
                    .position(x: x + w / 2, y: geo.size.height / 2)
            }
        }
    }
}

// MARK: - Slide transition + toast/error (PlayerView extension)

extension PlayerView {

    // MARK: - Slide transition

    /// Animates the current content off-screen in `direction` (-1 = left, +1 = right),
    /// runs `action` to load the next/previous video, then slides the new content in
    /// from the opposite side.
    func performHorizontalTransition(direction: CGFloat, screenWidth: CGFloat, action: @escaping () -> Void) {
        // Set the re-entry guard synchronously so any concurrent gesture event
        // arriving before the Task runs still sees isTransitioning == true.
        isTransitioning = true
        // Defer ALL SwiftUI state mutations (incl. the initial slide-out animation)
        // into the async Task so none of them execute synchronously inside UIKit's
        // touch-event delivery pass. On iOS 26 the UpdateCycle framework throws when
        // @Observable/@State mutations happen synchronously during event dispatch.
        Task { @MainActor in
            withAnimation(AppMotion.standard) {
                slideOffset = direction * screenWidth
            }
            try? await Task.sleep(for: .milliseconds(220))
            action()  // load new video, clears AVPlayer
            slideOffset = -direction * screenWidth  // snap to opposite side (off-screen)
            withAnimation(AppMotion.standard) {
                slideOffset = 0  // slide new content in
            }
            try? await Task.sleep(for: .milliseconds(220))
            isTransitioning = false
        }
    }

    // MARK: - Toast / error

    var sponsorSkipToast: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                if let seg = vm.currentToastSegment {
                    Button("Skip \(seg.category.displayName)") {
                        vm.skipToastSegment()
                    }
                    .buttonStyle(.glass(PlayerControlsOverlay.glass))
                    .padding()
                    .transition(.move(edge: .trailing))
                }
            }
        }
        .animation(AppMotion.standard, value: vm.currentToastSegment?.id)
    }

    // Returns true when the error is an IP/VPN block (APIError.ipBlocked).
    // Extracted to a separate function so the Swift type-checker does not have to
    // resolve a closure-in-body pattern while simultaneously inferring `some View`.
    private func isIPBlockError(_ err: Error) -> Bool {
        if let apiError = err as? APIError, case .ipBlocked = apiError { return true }
        return false
    }

    // Returns true when the error requires the user to sign in (APIError.signInRequired).
    // Retrying is futile — show a "Sign in" button instead of "Try again".
    private func isSignInRequiredError(_ err: Error) -> Bool {
        if let apiError = err as? APIError, case .signInRequired = apiError { return true }
        return false
    }

    @ViewBuilder
    func errorBanner(_ err: Error) -> some View {
        // IP-block errors show a specific message and no retry button — retrying
        // with the same IP will also fail and may extend the YouTube block duration.
        let isIPBlock = isIPBlockError(err)
        let isSignInRequired = isSignInRequiredError(err)
        VStack(spacing: 12) {
            HStack {
                Image(systemName: AppSymbol.warning)
                    .foregroundStyle(.white)
                Text(err.localizedDescription)
                    .font(.callout)
                    .foregroundStyle(.white)
            }
            if !isIPBlock && !isSignInRequired {
                Button {
                    vm.retryLoad()
                } label: {
                    Text("Try again")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                        .background(Color.white)
                        .clipShape(Capsule())
                }
                .accessibilityIdentifier(AccessibilityID.Player.retryButton)
            }
            if isSignInRequired {
                SignInButtonView()
            }
        }
        .padding()
        .background(.black.opacity(0.75))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding()
        // A container element, so the id does not overwrite the children's (QA-038).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(isIPBlock ? AccessibilityID.Player.ipBlockBanner : AccessibilityID.Player.errorBanner)
    }
}

// MARK: - Sign-in button (age-restricted / login-required errors)
//
// Isolated into its own view so the @State sheet-presentation flag lives in a
// dedicated scope.  PlayerControlsOverlay cannot hold its own mutable @State in
// the extension methods where this is used, so we delegate to this tiny helper.
private struct SignInButtonView: View {
    @State private var showSignIn = false

    var body: some View {
        Button {
            showSignIn = true
        } label: {
            Text("Sign in")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(Color.white)
                .clipShape(Capsule())
        }
        .accessibilityIdentifier("player.signInButton")
        .sheet(isPresented: $showSignIn) { SignInView() }
    }
}
