import AVFoundation
import AVKit
import SmartTubeIOSCore
import SwiftUI
import UIKit
import os

// MARK: - PlayerView
//
// Full-screen video player.  Wraps AVKit's `VideoPlayer` and overlays
// custom controls, chapter markers, and SponsorBlock skip toasts.
// Mirrors the Android `PlaybackFragment`.

public struct PlayerView: View {
    public let video: Video
    @Environment(PlayerStateStore.self) var playerState
    var vm: PlaybackViewModel { playerState.vm }
    @Environment(\.scenePhase) var scenePhase
    @Environment(\.dismiss) var dismiss
    @Environment(SettingsStore.self) var store
    @Environment(AuthService.self) var authService
    @State var showSpeedPicker = false
    @State var showQualityPicker = false
    @State var showCaptionPicker = false
    @State var showAudioTrackPicker = false
    @State var showSleepTimerPicker = false
    @State var showMoreMenu = false
    @State var moreMenuContentHeight: CGFloat = 0
    @State var showDescriptionSheet = false
    @State var showCommentsSheet = false
    @State var slideOffset: CGFloat = 0
    @State var isTransitioning = false
    @State var channelDestination: ChannelDestination?
    @State var downloadAlertItem: DownloadAlertItem?
    @State var pipController: AVPictureInPictureController?
    @State var pipDelegate: PiPDelegate?
    @State var isPiPActive: Bool = false
    @State var isLandscapeLocked = false
    var playerLayer: AVPlayerLayer { playerState.playerHostView.playerLayer }
    @Environment(\.verticalSizeClass) var verticalSizeClass
    /// True while the app is backgrounded. Prevents `onDisappear` from calling
    /// `suspend()` when iOS fires it as a side-effect of backgrounding rather
    /// than actual navigation away from the player.
    @State var isInBackground = false
    /// True while this PlayerView instance is the top-most visible view.
    /// Guards scenePhase handlers so only the visible instance calls handleForeground/handleBackground,
    /// preventing ghost VMs from resuming audio when a new PlayerView is pushed on top.
    @State var isVisible = false
    /// Drives the brief "Fit" / "Fill" toast shown after a double-tap scale toggle.
    @State var scaleToast: String?
    /// Drives the brief seek-direction toast shown after a double-tap in the left/right zone.
    @State var seekToastMessage: String?
    /// Drives the quality-change toast shown after the user picks a resolution.
    @State var qualityToastMessage: String?

    public init(video: Video, api: InnerTubeAPI) {
        self.video = video
    }

    public var body: some View {
        bodyWithLifecycleModifiers
    }

    // MARK: - Lifecycle + full player body
    // bodyWithLifecycleModifiers, makeControlsOverlay
    // → PlayerView+Lifecycle.swift

    // MARK: - Control elements
    // PlayerControlsOverlay (playPauseButton, seekButton, progressBar, etc.)
    // → PlayerView+ControlElements.swift

    // MARK: - Picker overlays + share sheet
    // qualityPickerOverlay / speedPickerOverlay / sleepTimerPickerOverlay
    // captionPickerOverlay / audioTrackPickerOverlay / presentShareSheet(url:)
    // → PlayerView+PickerOverlays.swift
}
