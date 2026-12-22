import AVFoundation
import AVKit
import SmartTubeIOSCore
import SwiftUI
import UIKit
import os

private let swipeLog = CrashlyticsLogger(category: "Player")

// MARK: - PlayerView Lifecycle
extension PlayerView {

    // MARK: - Title and back-button overlay
    //
    // Extracted from bodyWithLifecycleModifiers to keep the Swift type-checker from
    // timing out on the cumulative modifier chain in that var (compiler error:
    // "unable to type-check this expression in reasonable time").
    @ViewBuilder
    private var titleAndBackButtonOverlay: some View {
        HStack(spacing: 0) {
            Button {
                swipeLog.notice(
                    "[PlayerView] backButton tapped — miniPlayerEnabled=\(store.settings.miniPlayerEnabled) presentation=\(String(describing: playerState.presentation))"
                )
                if store.settings.miniPlayerEnabled { playerState.minimize() } else { playerState.stop() }
                swipeLog.notice(
                    "[PlayerView] backButton — done, presentation=\(String(describing: playerState.presentation))")
            } label: {
                Color.clear.frame(width: 60, height: 60)
            }
            .accessibilityIdentifier("player.backButton")
            Text(vm.playerInfo?.video.title ?? video.title)
                .font(.caption)
                .opacity(0)  // visually invisible (including emoji), accessible
                .accessibilityIdentifier("player.titleLabel")
                .accessibilityLabel(vm.playerInfo?.video.title ?? video.title)
                // macOS AX prunes opacity-0 elements by default — force the element
                // into the accessibility tree so XCUITest can always read it.
                .accessibilityHidden(false)
                .allowsHitTesting(false)
            // Probe stream result — only present during single-method probe runs.
            // Exposes the stream type + max resolution so StreamMethodProbeUITests
            // can read it without needing to parse device logs.
            if let result = vm.probeStreamResult {
                Text(result)
                    .font(.caption)
                    .opacity(0)
                    .accessibilityIdentifier("player.probeStreamResult")
                    .accessibilityLabel(result)
                    .accessibilityHidden(false)
                    .allowsHitTesting(false)
            }
        }
        .padding(.top, 60)
    }

    // MARK: - Player content base view
    //
    // Contains the GeometryReader / ZStack with AVLayer, controls, and iOS swipe gesture.
    // Extracted from bodyWithLifecycleModifiers so the Swift type-checker handles each
    // property in a separate inference scope (compiler error: "unable to type-check
    // this expression in reasonable time").
    private var playerContentView: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()

                // FullScreenPlayerLayerView: wraps PersistentPlayerHostView so the AVPlayerLayer
                // survives PlayerView dismiss/re-present cycles (mini-player feature).
                FullScreenPlayerLayerView(
                    hostView: playerState.playerHostView,
                    videoGravity: store.settings.videoGravityMode.avGravity
                )
                .ignoresSafeArea()
                .accessibilityHidden(true)
                // Audio-only mode: overlay the thumbnail over the (hidden) player layer.
                // The AVPlayerLayer stays in the hierarchy so PiP attachment is undisturbed.
                if vm.isAudioOnlyMode {
                    audioOnlyThumbnailOverlay
                }

                // Horizontal swipe layer: left → next video, right → previous video.
                // Uses UIKit-level UIPanGestureRecognizer so it fires above AVPlayerLayer.
                PlayerSwipeGestureOverlay(
                    onSwipeLeft: {
                        swipeLog.debug(
                            "[swipe-overlay] onSwipeLeft — isTransitioning=\(isTransitioning) isScrubbing=\(vm.isScrubbing) controlsVisible=\(vm.controlsVisible) hasNext=\(vm.hasNext)"
                        )
                        guard !isTransitioning else { return }
                        if vm.hasNext {
                            performHorizontalTransition(direction: -1, screenWidth: geo.size.width) { vm.playNext() }
                        } else {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { slideOffset = 0 }
                        }
                    },
                    onSwipeRight: {
                        swipeLog.debug(
                            "[swipe-overlay] onSwipeRight — isTransitioning=\(isTransitioning) isScrubbing=\(vm.isScrubbing) controlsVisible=\(vm.controlsVisible) hasPrevious=\(vm.hasPrevious)"
                        )
                        guard !isTransitioning else { return }
                        if vm.hasPrevious {
                            performHorizontalTransition(direction: 1, screenWidth: geo.size.width) { vm.playPrevious() }
                        } else {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { slideOffset = 0 }
                        }
                    },
                    onTap: {
                        // Suppress toggle-controls when end cards are active — taps belong to the cards.
                        if !vm.hasVisibleEndCards { vm.toggleControls() }
                    },
                    onDoubleTap: { normalizedX in
                        if normalizedX < 1.0 / 3.0 {
                            vm.seekRelative(seconds: -Double(store.settings.seekBackSeconds))
                            seekToastMessage = "← \(store.settings.seekBackSeconds)s"
                        } else if normalizedX > 2.0 / 3.0 {
                            vm.seekRelative(seconds: Double(store.settings.seekForwardSeconds))
                            seekToastMessage = "\(store.settings.seekForwardSeconds)s →"
                        } else {
                            let newMode: AppSettings.VideoGravityMode =
                                store.settings.videoGravityMode == .fit ? .fill : .fit
                            store.settings.videoGravityMode = newMode
                            scaleToast = newMode == .fill ? "Fill" : "Fit"
                            seekToastMessage = newMode == .fill ? "Fill" : "Fit"  // diagnostic: also set seekToast
                        }
                    },
                    onTwoFingerTap: { vm.toggleStatsForNerds() },
                    onPanChanged: { dx in
                        guard !isTransitioning else { return }
                        if (dx < 0 && vm.hasNext) || (dx > 0 && vm.hasPrevious) {
                            slideOffset = dx
                        } else {
                            slideOffset = dx * 0.15
                        }
                    },
                    onSwipeCancelled: {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { slideOffset = 0 }
                    },
                    onLongPressStart: { vm.beginHoldSpeed() },
                    onLongPressEnd: { vm.endHoldSpeed() },
                    onSwipeDown: { store.settings.miniPlayerEnabled ? playerState.minimize() : playerState.stop() },
                    // Disabled during scrubbing so the Slider can claim touches uncontested.
                    // Also disabled when controls are visible so SwiftUI buttons (Menu, etc.)
                    // receive touches directly without UIKit gesture interference.
                    isEnabled: !vm.isScrubbing && !vm.controlsVisible
                )
                .ignoresSafeArea()
                .accessibilityHidden(true)

                // Loading spinner
                if vm.isLoading {
                    VStack(spacing: 12) {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .tint(.white)
                            .scaleEffect(1.5)
                        if let msg = vm.retryStatusMessage {
                            Text(msg)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.75))
                                .transition(.opacity)
                                .animation(.easeInOut(duration: 0.3), value: vm.retryStatusMessage)
                        }
                    }
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.2), value: vm.isLoading)
                    .allowsHitTesting(false)
                }

                // Hold-to-speed badge — shown while user long-presses to boost to 2×
                if vm.isHoldingToSpeed {
                    HoldSpeedBadge()
                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                        .animation(.easeOut(duration: 0.15), value: vm.isHoldingToSpeed)
                }

                // Custom overlay controls
                if vm.controlsVisible {
                    makeControlsOverlay(size: geo.size, safeAreaInsets: geo.safeAreaInsets)
                        .ignoresSafeArea()
                        .transition(.opacity)
                        .animation(.easeInOut(duration: 0.25), value: vm.controlsVisible)
                        // Allow horizontal swipe navigation even when the controls overlay is
                        // on screen.  .simultaneousGesture fires alongside button taps so the
                        // controls remain fully interactive; only clear horizontal drags
                        // (abs(dx) > abs(dy), distance > 50 pt) trigger navigation.
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 50, coordinateSpace: .global)
                                .onEnded { value in
                                    let dx = value.translation.width
                                    let dy = value.translation.height
                                    guard !isTransitioning, !vm.isScrubbing else { return }
                                    // Swipe-down → minimize to mini-player (or stop if disabled)
                                    if dy > 50, abs(dy) > abs(dx) {
                                        store.settings.miniPlayerEnabled ? playerState.minimize() : playerState.stop()
                                        return
                                    }
                                    guard abs(dx) > abs(dy) else { return }
                                    if dx < 0, vm.hasNext {
                                        performHorizontalTransition(direction: -1, screenWidth: geo.size.width) {
                                            vm.playNext()
                                        }
                                    } else if dx > 0, vm.hasPrevious {
                                        performHorizontalTransition(direction: 1, screenWidth: geo.size.width) {
                                            vm.playPrevious()
                                        }
                                    }
                                }
                        )
                }

                // Error banner
                if let err = vm.error {
                    errorBanner(err)
                }

                // SponsorBlock skip toast
                sponsorSkipToast

                // Caption cue overlay — shown when a track is selected and a cue is active
                if let cue = vm.currentCaptionCue {
                    VStack(spacing: 0) {
                        Spacer()
                        CaptionCueView(text: cue.text)
                            // When controls are visible the scrub bar + bottom controls
                            // occupy ~130pt. Push captions above that area. When controls
                            // are hidden, a small margin from the safe-area bottom is enough.
                            .padding(.bottom, vm.controlsVisible ? 130 : 24)
                            .animation(.easeInOut(duration: 0.2), value: vm.controlsVisible)
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                }

                // End cards — shown in the final seconds of a video.
                // Displayed regardless of controls visibility, matching official YouTube behaviour.
                if !vm.endCards.isEmpty {
                    EndCardOverlay(
                        cards: vm.endCards,
                        currentTime: vm.currentTime,
                        onSelect: { card in
                            guard let videoId = card.videoId else { return }
                            let video = Video(
                                id: videoId,
                                title: card.title,
                                channelTitle: "",
                                thumbnailURL: card.thumbnailURL
                            )
                            CrashlyticsLogger.setIntendedVideo(id: videoId, title: card.title)
                            vm.load(video: video)
                        }
                    )
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.25), value: vm.controlsVisible)
                }

                // Stats for Nerds overlay (toggled by two-finger tap)
                if vm.statsForNerdsVisible {
                    StatsForNerdsOverlay(snapshot: vm.statsSnapshot)
                        .transition(.opacity)
                        .animation(.easeInOut(duration: 0.2), value: vm.statsForNerdsVisible)
                }

                // Picker / sheet overlays — see PlayerView+Overlays.swift
                overlayStack
            }
            .offset(x: slideOffset)
        }
        .background(Color.black.ignoresSafeArea())
        .toast(message: $scaleToast)
        .toast(message: $seekToastMessage)
        .toast(message: $qualityToastMessage)
        .toast(message: Binding(get: { vm.toastMessage }, set: { vm.toastMessage = $0 }))
    }

    // MARK: - Full player body with lifecycle modifiers
    //
    // Extracted from body so the compiled symbol for `body` shrinks from ~16 KB to ~100 bytes.
    // All lifecycle wiring (onAppear, onChange, tvOS focus, navigation, alerts) lives here
    // as its own compiled function, keeping the type tree out of PlayerView.body.

    var bodyWithLifecycleModifiers: some View {
        // Group branches by platform so each branch has its own type-inference scope.
        // Platform-specific toolbar and nav-bar modifiers live inside each branch to
        // avoid conditional-compilation mid-chain (not allowed outside @ViewBuilder).
        Group {
            playerContentView
                .navigationBarHidden(true)
                .statusBarHidden(true)
                .toolbar(.hidden, for: .tabBar)
        }
        // Always-visible title badge so XCUITest can read the current video title
        // without waiting for the controls overlay to be shown.
        // Also provides an always-accessible back button for UI automation.
        .overlay(alignment: .topLeading) {
            titleAndBackButtonOverlay
        }
        .onAppear {
            swipeLog.notice("[PlayerView] onAppear id=\(video.id)")
            isVisible = true
            // fix12: Post UIAccessibility.screenChanged so XCTest's accessibility engine
            // immediately re-checks the hierarchy after this view appears. Without this,
            // XCTest polls at ~0.25s intervals and may take 1.0-1.5s to find player.titleLabel
            // even when it is already in the tree. With this notification, XCTest wakes and
            // finds the element in the next snapshot (~0.1-0.2s). Harmless in production.
            UIAccessibility.post(notification: .screenChanged, argument: nil)
            swipeLog.notice("[orientation] onAppear — calling beginGeneratingDeviceOrientationNotifications")
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
            let rawOrientation = UIDevice.current.orientation
            let physicallyLandscape: Bool
            if rawOrientation.isLandscape || rawOrientation.isPortrait {
                // OS has delivered a definitive device orientation.
                physicallyLandscape = rawOrientation.isLandscape
            } else {
                // rawOrientation is .unknown, .faceUp, or .faceDown — OS has not yet
                // delivered the first orientation notification. Fall back to the window
                // scene's interface orientation, which is always valid (it reflects the
                // status-bar orientation rather than the physical device sensor).
                let windowScene = UIApplication.shared.connectedScenes
                    .compactMap { $0 as? UIWindowScene }
                    .first
                physicallyLandscape = windowScene?.interfaceOrientation.isLandscape ?? false
                swipeLog.notice(
                    "[orientation] onAppear — rawOrientation=\(rawOrientation.rawValue) is ambiguous; using windowScene interfaceOrientation=\(windowScene?.interfaceOrientation.rawValue ?? -1)"
                )
            }
            let alwaysPlayOnAppear = store.settings.landscapeAlwaysPlay
            let isLandscapeOnAppear = alwaysPlayOnAppear || physicallyLandscape
            vm.isLandscape = isLandscapeOnAppear
            swipeLog.notice(
                "[orientation] onAppear — rawOrientation=\(rawOrientation.rawValue) physicallyLandscape=\(physicallyLandscape) landscapeAlwaysPlay=\(alwaysPlayOnAppear) → isLandscape=\(isLandscapeOnAppear)"
            )
            if alwaysPlayOnAppear {
                swipeLog.notice("[orientation] onAppear — landscapeAlwaysPlay=true, setting playerIsActive=true")
                OrientationManager.shared.playerIsActive = true
            } else {
                swipeLog.notice("[orientation] onAppear — landscapeAlwaysPlay=false, playerIsActive remains false")
            }
            // On iOS, PlayerStateStore.play(video:) already called vm.load() before
            // presenting. Only sync current user preferences; the video is already loading.
            vm.setPlaybackSpeed(store.settings.playbackSpeed)
            vm.updateSettings(store.settings)
            vm.updateAuthToken(authService.accessToken)
            vm.updateSAPISID(authService.sapisid)
            if ProcessInfo.processInfo.arguments.contains("--uitesting-open-more-menu") {
                swipeLog.notice(
                    "[PlayerView] --uitesting-open-more-menu launch arg detected — scheduling showMoreMenu=true")
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    swipeLog.notice("[PlayerView] --uitesting-open-more-menu: setting showMoreMenu=true")
                    showMoreMenu = true
                }
            }
            // UI testing only: force-show controls and cancel the auto-hide timer so
            // the controls overlay stays on screen for the duration of the test.
            // Works correctly because vm.load() was already called from PlayerStateStore.play()
            // before this view appears, so controlsVisible was reset to false by load()
            // and we can unconditionally restore it here.
            if ProcessInfo.processInfo.arguments.contains("--uitesting-show-controls") {
                swipeLog.notice("[PlayerView] --uitesting-show-controls launch arg detected — showing controls")
                vm.showControls()
                vm.cancelControlsHide()
            }
        }
        .onDisappear {
            swipeLog.notice("[PlayerView] onDisappear id=\(video.id) isInBackground=\(isInBackground)")
            isVisible = false
            guard !isInBackground else { return }
            let rawOrientationOnDisappear = UIDevice.current.orientation
            swipeLog.notice(
                "[orientation] onDisappear — rawOrientation=\(rawOrientationOnDisappear.rawValue) isLandscape was \(vm.isLandscape), playerIsActive was \(OrientationManager.shared.playerIsActive)"
            )
            OrientationManager.shared.playerIsActive = false
            vm.isLandscape = false
            swipeLog.notice(
                "[orientation] onDisappear — playerIsActive=false isLandscape=false, calling endGeneratingDeviceOrientationNotifications"
            )
            UIDevice.current.endGeneratingDeviceOrientationNotifications()
            // Skip suspend when minimizing to mini-player — playback should continue.
            guard playerState.presentation != .miniPlayer else { return }
            // Player view is being fully dismissed — release PiP controller so the
            // next play session creates a fresh one bound to the current playerLayer.
            pipController = nil
            pipDelegate = nil
            vm.suspend()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                isInBackground = true
                if isVisible { vm.handleBackground() }
            case .active:
                isInBackground = false
                if isVisible { vm.handleForeground() }
            default:
                break
            }
        }
        // Create the PiP controller the first time the player actually starts
        // playing — AVPlayer must have a ready item for isPictureInPicturePossible
        // to ever become true. Creating it at view-appear time (before any item
        // is loaded) means it stays permanently inert.
        .onChange(of: vm.isPlaying) { _, playing in
            let pipUITestingOverride = ProcessInfo.processInfo.arguments.contains("--uitesting-enable-pip")
            guard playing, pipController == nil,
                playerLayer.player != nil,
                store.settings.pipEnabled,
                pipUITestingOverride || AVPictureInPictureController.isPictureInPictureSupported()
            else { return }
            let pip = AVPictureInPictureController(playerLayer: playerLayer)
            pip?.canStartPictureInPictureAutomaticallyFromInline = true
            let delegate = PiPDelegate(
                onActiveChange: { active in isPiPActive = active },
                onDidStart: { vm.updateNowPlayingInfo() }
            )
            pip?.delegate = delegate
            pipDelegate = delegate
            pipController = pip
        }
        // When PiP ends (user returns to app), release the stale controller so the
        // next background exit creates a fresh one attached to the current playerLayer.
        .onChange(of: isPiPActive) { wasActive, isActive in
            guard wasActive, !isActive else { return }
            pipController = nil
            pipDelegate = nil
        }
        // Update isLandscape when the device physically rotates.
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            let orientation = UIDevice.current.orientation
            swipeLog.notice(
                "[orientation] orientationDidChange — rawValue=\(orientation.rawValue) isValidInterfaceOrientation=\(orientation.isValidInterfaceOrientation) isLandscape=\(orientation.isLandscape) isPortrait=\(orientation.isPortrait)"
            )
            guard orientation.isValidInterfaceOrientation else {
                swipeLog.notice(
                    "[orientation] orientationDidChange — skipped (not a valid interface orientation, e.g. face-up/face-down/unknown)"
                )
                return
            }
            let alwaysLandscape = store.settings.landscapeAlwaysPlay
            let physicalLandscape = orientation.isLandscape
            let newIsLandscape = isLandscapeLocked || alwaysLandscape || physicalLandscape
            let prevIsLandscape = vm.isLandscape
            let prevPlayerIsActive = OrientationManager.shared.playerIsActive
            vm.isLandscape = newIsLandscape
            OrientationManager.shared.playerIsActive = newIsLandscape
            swipeLog.notice(
                "[orientation] orientationDidChange — landscapeLocked=\(isLandscapeLocked) landscapeAlwaysPlay=\(alwaysLandscape) physicalLandscape=\(physicalLandscape) isLandscape: \(prevIsLandscape) → \(newIsLandscape) playerIsActive: \(prevPlayerIsActive) → \(newIsLandscape)"
            )
        }
        // Keep isLandscape in sync when the user toggles "Landscape Always Play" while
        // the player is on screen.
        .onChange(of: store.settings.landscapeAlwaysPlay) { oldValue, alwaysLandscape in
            let rawOrientation = UIDevice.current.orientation
            let physicallyLandscape = rawOrientation.isLandscape
            let newIsLandscape = isLandscapeLocked || alwaysLandscape || physicallyLandscape
            let prevIsLandscape = vm.isLandscape
            let prevPlayerIsActive = OrientationManager.shared.playerIsActive
            vm.isLandscape = newIsLandscape
            OrientationManager.shared.playerIsActive = isLandscapeLocked || alwaysLandscape
            swipeLog.notice(
                "[orientation] landscapeAlwaysPlay: \(oldValue) → \(alwaysLandscape) landscapeLocked=\(isLandscapeLocked) rawOrientation=\(rawOrientation.rawValue) physicallyLandscape=\(physicallyLandscape) isLandscape: \(prevIsLandscape) → \(newIsLandscape) playerIsActive: \(prevPlayerIsActive) → \(isLandscapeLocked || alwaysLandscape)"
            )
        }
        // Apply orientation immediately when the lock button is tapped.
        .onChange(of: isLandscapeLocked) { oldValue, isLocked in
            let rawOrientation = UIDevice.current.orientation
            let physicallyLandscape = rawOrientation.isLandscape
            let alwaysLandscape = store.settings.landscapeAlwaysPlay
            let newIsLandscape = isLocked || alwaysLandscape || physicallyLandscape
            let prevIsLandscape = vm.isLandscape
            let prevPlayerIsActive = OrientationManager.shared.playerIsActive
            vm.isLandscape = newIsLandscape
            OrientationManager.shared.playerIsActive = isLocked || alwaysLandscape
            swipeLog.notice(
                "[orientation] landscapeLocked: \(oldValue) → \(isLocked) alwaysLandscape=\(alwaysLandscape) physicallyLandscape=\(physicallyLandscape) isLandscape: \(prevIsLandscape) → \(newIsLandscape) playerIsActive: \(prevPlayerIsActive) → \(isLocked || alwaysLandscape)"
            )
        }
        .navigationDestination(item: $channelDestination) { dest in
            ChannelView(channelId: dest.channelId)
        }
        // Intercept smarttube://seek/<seconds> links emitted by timestamp spans in
        // descriptions and comments, and forward them to the player seek function.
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

    // MARK: - Controls overlay

    /// Constructs the platform-appropriate `PlayerControlsOverlay` for this view.
    @ViewBuilder
    private func makeControlsOverlay(size: CGSize, safeAreaInsets: EdgeInsets) -> some View {
        PlayerControlsOverlay(
            size: size,
            safeAreaInsets: safeAreaInsets,
            video: video,
            showMoreMenu: $showMoreMenu,
            channelDestination: $channelDestination,
            pipController: $pipController,
            isPiPActive: $isPiPActive,
            isLandscapeLocked: $isLandscapeLocked,
            showQualityPicker: $showQualityPicker,
            showSpeedPicker: $showSpeedPicker,
            showAudioTrackPicker: $showAudioTrackPicker,
            showSleepTimerPicker: $showSleepTimerPicker
        )
    }

    // MARK: - Audio-only thumbnail overlay

    /// Shown in place of the video layer when `vm.isAudioOnlyMode == true`.
    /// The AVPlayerLayer is kept in the hierarchy (for PiP continuity) but covered by this view.
    @ViewBuilder
    var audioOnlyThumbnailOverlay: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let thumb = vm.playerInfo?.video.thumbnailURL {
                AsyncImage(url: thumb) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 280)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    case .failure:
                        Image(systemName: "music.note")
                            .font(.system(size: 48))
                            .foregroundStyle(.white.opacity(0.6))
                    default:
                        ProgressView()
                            .tint(.white)
                    }
                }
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 48))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .ignoresSafeArea()
        .accessibilityLabel("Audio only — thumbnail")
        .accessibilityIdentifier("player.audioOnlyOverlay")
    }
}
