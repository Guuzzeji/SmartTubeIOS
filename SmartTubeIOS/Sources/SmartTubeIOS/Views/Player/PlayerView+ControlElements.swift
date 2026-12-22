import AVFoundation
import AVKit
import SmartTubeIOSCore
import SwiftUI
import UIKit

private let controlsLog = CrashlyticsLogger(category: "Player")

// MARK: - PlayerControlsOverlay
//
// Dedicated view for the interactive transport controls overlaid on the player.
// Extracted from PlayerView.body to reduce the compiled function size and
// the Swift generic type tree depth in __swift5_typeref.

struct PlayerControlsOverlay: View {
    let size: CGSize
    let safeAreaInsets: EdgeInsets
    let video: Video
    let pipController: AVPictureInPictureController?
    let isPiPActive: Bool
    @Binding var isLandscapeLocked: Bool
    @Environment(PlayerStateStore.self) private var playerState
    var vm: PlaybackViewModel { playerState.vm }
    @Environment(SettingsStore.self) var store
    @Environment(AuthService.self) private var auth

    var body: some View {
        ZStack {
            // Flat scrim (no gradient) so white glyphs stay legible; tapping it hides the controls.
            Color.black.opacity(0.3)
                .contentShape(Rectangle())
                .onTapGesture {
                    controlsLog.notice("[controls] scrim tap — controlsVisible=\(vm.controlsVisible)")
                    vm.toggleControls()
                }
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                transport
                Spacer(minLength: 0)
                bottomBar
            }
            .padding(.top, max(safeAreaInsets.top, 8))
            .padding(.bottom, max(safeAreaInsets.bottom, 8))
            .padding(.leading, safeAreaInsets.leading + 12)
            .padding(.trailing, safeAreaInsets.trailing + 12)
        }
        .foregroundStyle(.white)
    }

    // MARK: - Top: Done + AirPlay

    private var topBar: some View {
        HStack {
            Button {
                if store.settings.miniPlayerEnabled { playerState.minimize() } else { playerState.stop() }
            } label: {
                glassIcon(AppSymbol.chevronDown)
            }
            .accessibilityLabel("Done")
            .accessibilityIdentifier("player.backButton")
            Spacer()
            AirPlayRoutePickerView()
                .frame(width: 40, height: 40)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("AirPlay")
        }
        .buttonStyle(.plain)
    }

    // MARK: - Middle: back, play/pause, forward

    private var transport: some View {
        HStack(spacing: 32) {
            seekButton(seconds: -store.settings.seekBackSeconds)
            playPauseButton
            seekButton(seconds: store.settings.seekForwardSeconds)
        }
        .buttonStyle(.plain)
        .disabled(vm.isLoading)
        .opacity(vm.isLoading ? 0.3 : 1)
    }

    // MARK: - Bottom: scrubber, time, PiP, captions, More, full screen

    private var bottomBar: some View {
        VStack(spacing: 4) {
            progressBar
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Text(formatDuration(vm.currentTime))
                        .accessibilityIdentifier("player.currentTimeLabel")
                    Text("/")
                        .accessibilityHidden(true)
                    Text(formatDuration(vm.duration))
                        .accessibilityIdentifier("player.durationLabel")
                }
                .font(.caption.weight(.medium).monospacedDigit())
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    if store.settings.pipEnabled, let pip = pipController {
                        Button {
                            if isPiPActive { pip.stopPictureInPicture() } else { pip.startPictureInPicture() }
                        } label: {
                            icon(isPiPActive ? AppSymbol.pipExit : AppSymbol.pipEnter)
                        }
                        .accessibilityLabel(isPiPActive ? "Stop picture in picture" : "Picture in picture")
                        .accessibilityIdentifier("player.pipButton")
                    }
                    if !vm.availableCaptions.isEmpty {
                        captionsMenu
                    }
                    moreMenu
                    Button {
                        isLandscapeLocked.toggle()
                    } label: {
                        icon(isLandscapeLocked ? AppSymbol.exitFullScreen : AppSymbol.enterFullScreen)
                    }
                    .accessibilityLabel(isLandscapeLocked ? "Exit full screen" : "Full screen")
                    .accessibilityIdentifier("player.landscapeLockButton")
                }
                .padding(.horizontal, 4)
                .glassEffect(.regular.interactive(), in: .capsule)
            }
            .buttonStyle(.plain)
        }
    }

    private var captionsMenu: some View {
        Menu {
            Button {
                vm.selectCaption(nil)
            } label: {
                checkLabel("Off", vm.selectedCaption == nil)
            }
            ForEach(vm.availableCaptions) { track in
                Button {
                    vm.selectCaption(track)
                } label: {
                    checkLabel(
                        track.isAutoGenerated ? "\(track.name) (auto)" : track.name, vm.selectedCaption?.id == track.id)
                }
            }
        } label: {
            icon(AppSymbol.captions)
        }
        .accessibilityLabel("Captions")
        .accessibilityIdentifier(AccessibilityID.Player.captionsMenu)
    }

    private var moreMenu: some View {
        Menu {
            if auth.isSignedIn {
                Section {
                    Button {
                        vm.like()
                    } label: {
                        Label(vm.likeStatus == .like ? "Liked" : "Like", systemImage: AppSymbol.thumbsUp)
                    }
                    .accessibilityIdentifier("player.moreMenu.likeRow")
                    Button {
                        vm.dislike()
                    } label: {
                        Label(vm.likeStatus == .dislike ? "Disliked" : "Dislike", systemImage: AppSymbol.thumbsDown)
                    }
                    .accessibilityIdentifier("player.moreMenu.dislikeRow")
                }
            }
            Menu {
                ForEach(AppSettings.availableSpeeds, id: \.self) { speed in
                    Button {
                        store.settings.playbackSpeed = speed
                        vm.setPlaybackSpeed(speed)
                    } label: {
                        checkLabel(speedText(speed), abs(store.settings.playbackSpeed - speed) < 0.01)
                    }
                }
            } label: {
                Label("Speed", systemImage: AppSymbol.speed)
                Text(speedText(store.settings.playbackSpeed))
            }
            if !vm.isAudioOnlyMode, !vm.availableFormats.isEmpty {
                Menu {
                    Button {
                        vm.selectFormat(nil)
                    } label: {
                        checkLabel("Auto", vm.selectedFormat == nil)
                    }
                    ForEach(vm.availableFormats) { format in
                        Button {
                            vm.selectFormat(format)
                            vm.toastMessage = "\(format.qualityLabel) · may take up to 30s"
                        } label: {
                            checkLabel(format.qualityLabel, vm.selectedFormat?.id == format.id)
                        }
                    }
                } label: {
                    Label("Quality", systemImage: AppSymbol.quality)
                    Text(
                        vm.selectedFormat?.qualityLabel
                            ?? (vm.pendingQualityLabel.isEmpty ? "Auto" : vm.pendingQualityLabel))
                }
            }
            if vm.availableAudioTracks.count > 1 {
                Menu {
                    Button {
                        vm.selectAudioTrack(nil)
                    } label: {
                        checkLabel("Auto", vm.selectedAudioTrack == nil)
                    }
                    ForEach(vm.availableAudioTracks) { track in
                        Button {
                            vm.selectAudioTrack(track)
                        } label: {
                            checkLabel(
                                track.isOriginal ? "\(track.name) (original)" : track.name,
                                vm.selectedAudioTrack?.id == track.id)
                        }
                    }
                } label: {
                    Label("Audio track", systemImage: AppSymbol.audioTrack)
                    Text(vm.selectedAudioTrack?.name ?? "Auto")
                }
            }
            Menu {
                Button {
                    vm.setSleepTimer(minutes: nil)
                } label: {
                    checkLabel("Off", vm.sleepTimerMinutes == nil)
                }
                ForEach(PlaybackViewModel.sleepTimerOptions, id: \.self) { minutes in
                    Button {
                        vm.setSleepTimer(minutes: minutes)
                    } label: {
                        checkLabel("\(minutes) min", vm.sleepTimerMinutes == minutes)
                    }
                }
            } label: {
                Label("Sleep timer", systemImage: AppSymbol.sleepTimer)
                Text(vm.sleepTimerMinutes.map { "\($0) min" } ?? "Off")
            }
            Button {
                vm.toggleAudioOnlyLive()
                store.settings.audioOnlyMode = vm.isAudioOnlyMode
            } label: {
                checkLabel("Audio only", store.settings.audioOnlyMode)
            }
            .accessibilityIdentifier("player.moreMenu.audioOnlyRow")
        } label: {
            icon(AppSymbol.more)
        }
        .accessibilityLabel("More")
        .accessibilityIdentifier("player.moreButton")
        // Warm every quality tier while the menu is up so a pick switches quickly.
        .simultaneousGesture(TapGesture().onEnded { Task { await vm.prefetchAllQualityTracks() } })
    }

    // MARK: - Helpers

    private func speedText(_ speed: Double) -> String {
        speed == 1.0 ? "Normal" : String(format: "%.2g", speed) + "×"
    }

    @ViewBuilder private func checkLabel(_ text: String, _ isSelected: Bool) -> some View {
        if isSelected {
            Label(text, systemImage: AppSymbol.checkmark)
        } else {
            Text(text)
        }
    }

    /// A 40pt tap target for the glass capsule rows.
    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.body.weight(.medium))
            .frame(width: 40, height: 40)
            .contentShape(Rectangle())
    }

    private func glassIcon(_ symbol: String) -> some View {
        icon(symbol).glassEffect(.regular.interactive(), in: .circle)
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
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .accessibilityLabel(vm.videoEnded ? "Replay" : (vm.isPlaying ? "Pause" : "Play"))
        .accessibilityIdentifier("player.playPauseButton")
    }

    // MARK: - Seek buttons

    func seekButton(seconds: Int) -> some View {
        Button {
            vm.seekRelative(seconds: TimeInterval(seconds))
        } label: {
            Image(systemName: AppSymbol.seek(seconds: seconds))
                .font(.title3.weight(.medium))
                .frame(width: 48, height: 48)
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .accessibilityLabel(seconds < 0 ? "Back \(-seconds) seconds" : "Forward \(seconds) seconds")
        .accessibilityIdentifier(seconds < 0 ? "player.seekBackButton" : "player.seekForwardButton")
    }

    // MARK: - Progress bar

    var progressBar: some View {
        iosProgressBar
    }

    var iosProgressBar: some View {
        // The outer GeometryReader gives the drag gesture the bar's width. The scrub
        // tooltip floats above the track as an overlay so it reserves no height —
        // the portrait watch page gives the whole player only 16:9 of the screen width.
        GeometryReader { geo in
            let hPad = Self.trackInset
            let trackW = max(geo.size.width - hPad * 2, 1)
            let time = vm.isScrubbing ? vm.scrubTime : vm.currentTime
            let progress = vm.duration > 0 ? CGFloat(time / vm.duration) : 0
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
            .overlay(alignment: .topLeading) {
                if vm.isScrubbing && vm.duration > 0 {
                    scrubTooltip(width: geo.size.width, thumbX: thumbX)
                }
            }
            .contentShape(Rectangle())
            // highPriorityGesture beats the chapter-marker tap areas and any parent gesture.
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let fraction = min(max((value.location.x - hPad) / trackW, 0), 1)
                        if !vm.isScrubbing { vm.beginScrubbing() }
                        vm.updateScrub(to: Double(fraction) * vm.duration)
                    }
                    .onEnded { _ in vm.commitScrub() }
            )
        }
        .frame(height: 28)
        .accessibilityIdentifier("player.progressBar")
    }

    /// Horizontal inset of the track inside the bar, so the thumb never clips.
    static let trackInset: CGFloat = 8

    private func scrubTooltip(width: CGFloat, thumbX: CGFloat) -> some View {
        let chapter = vm.chapters.last(where: { $0.startTime <= vm.scrubTime })
        let labelW: CGFloat = chapter != nil ? min(width * 0.5, 180) : 64
        let x = min(max(thumbX - labelW / 2, 0), width - labelW)
        return VStack(spacing: 2) {
            if let chapter {
                Text(chapter.title)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
            }
            Text(formatDuration(vm.scrubTime))
                .font(.caption.weight(.medium).monospacedDigit())
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(width: labelW)
        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
        .offset(x: x, y: -44)
        .allowsHitTesting(false)
    }

    // Chapter tick marks on the progress bar — small white notches at each chapter boundary.
    // Each tick has a 24×44 pt transparent tap area so the user can tap to jump to it.
    var chapterMarkers: some View {
        GeometryReader { geo in
            let hPad = Self.trackInset
            let trackW = geo.size.width - hPad * 2
            ForEach(vm.chapters) { chapter in
                let x = hPad + trackW * CGFloat(chapter.startTime / max(vm.duration, 1))
                ZStack {
                    // Invisible enlarged hit area
                    Color.clear
                        .frame(width: 24, height: 44)
                    // Visible tick
                    Rectangle()
                        .fill(Color.white.opacity(0.85))
                        .frame(width: 2, height: 12)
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
            withAnimation(.easeIn(duration: 0.2)) {
                slideOffset = direction * screenWidth
            }
            try? await Task.sleep(for: .milliseconds(220))
            action()  // load new video, clears AVPlayer
            slideOffset = -direction * screenWidth  // snap to opposite side (off-screen)
            withAnimation(.easeOut(duration: 0.25)) {
                slideOffset = 0  // slide new content in
            }
            try? await Task.sleep(for: .milliseconds(270))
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
                    .buttonStyle(.borderedProminent)
                    .tint(seg.category.color)
                    .padding()
                    .transition(.move(edge: .trailing))
                }
            }
        }
        .animation(.easeInOut, value: vm.currentToastSegment?.id)
    }

    // Returns true when the error is an IP/VPN block (APIError.ipBlocked).
    // Extracted to a separate function so the Swift type-checker does not have to
    // resolve a closure-in-body pattern while simultaneously inferring `some View`.
    private func isIPBlockError(_ err: Error) -> Bool {
        if let apiError = err as? APIError, case .ipBlocked = apiError { return true }
        return false
    }

    // Returns true when the error requires the user to sign in (APIError.signInRequired).
    // Retrying is futile — show a "Sign In" button instead of "Try Again".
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
                    .foregroundStyle(.yellow)
                Text(err.localizedDescription)
                    .font(.callout)
                    .foregroundStyle(.white)
            }
            if !isIPBlock && !isSignInRequired {
                Button {
                    vm.retryLoad()
                } label: {
                    Text("Try Again")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                        .background(Color.white)
                        .clipShape(Capsule())
                }
                .accessibilityIdentifier("player.retryButton")
            }
            if isSignInRequired {
                SignInButtonView()
            }
        }
        .padding()
        .background(.black.opacity(0.75))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding()
        .accessibilityIdentifier(isIPBlock ? "player.ipBlockBanner" : "player.errorBanner")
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
            Text("Sign In")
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
