import AVFoundation
import AVKit
import SmartTubeIOSCore
import SwiftUI
import UIKit
import os

// MARK: - PlayerView
//
// The AVPlayer surface: the persistent player layer plus gestures, glass controls,
// captions, end cards and SponsorBlock toasts. WatchView hosts it as the 16:9 player
// pinned atop the watch page, and full screen in landscape.

public struct PlayerView: View {
    public let video: Video
    @Environment(PlayerStateStore.self) var playerState
    var vm: PlaybackViewModel { playerState.vm }
    @Environment(\.scenePhase) var scenePhase
    /// `.compact` once the window is landscape. For layout only, so it follows the rotation;
    /// everything else asks `isFullScreen`.
    @Environment(\.verticalSizeClass) var verticalSizeClass

    /// Full screen (landscape) draws edge to edge; the inline watch-page player keeps
    /// every layer inside its 16:9 frame, or the video centers on a taller box and crops.
    var fullScreenEdges: Edge.Set { verticalSizeClass == .compact ? .all : [] }
    @Environment(SettingsStore.self) var store
    @Environment(AuthService.self) var authService
    @State var slideOffset: CGFloat = 0
    @State var isTransitioning = false
    var pipController: AVPictureInPictureController? { playerState.pipController }
    var isPiPActive: Bool { playerState.isPiPActive }
    var isFullScreen: Bool { OrientationManager.shared.isFullScreen }
    var playerLayer: AVPlayerLayer { playerState.playerHostView.playerLayer }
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

    public init(video: Video, api: InnerTubeAPI) {
        self.video = video
    }

    public var body: some View {
        // The player chrome is always dark, whatever the app's appearance.
        bodyWithLifecycleModifiers
            .environment(\.colorScheme, .dark)
    }

    // Lifecycle + player body → PlayerView+Lifecycle.swift
    // Controls (PlayerControlsOverlay) → PlayerView+ControlElements.swift
}
