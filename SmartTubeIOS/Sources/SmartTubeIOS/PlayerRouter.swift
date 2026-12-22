import Foundation
import SmartTubeIOSCore

// MARK: - PlayerRouter
//
// Single "open this video" decision point.
//
// Every place in the app that lets the user tap a video (Home, Search, Browse,
// Channel, Playlist, Library, RSS, and the deep-link / Share-Extension handlers
// in RootView) calls `open(video:api:)` instead of reaching into
// `PlayerStateStore` or `TOSPlayerStateStore` directly. That keeps the
// AVPlayer-vs-TOS routing decision — and the mini-player conflict rule — in one
// place instead of duplicated across every view.
//
// Routing rules (ADR-0010):
//   - AVPlayer (`PlayerStateStore`) plays every video by default.
//   - When the AVPlayer pipeline exhausts every stream source for a video
//     (`PlaybackViewModel.onStreamsExhausted`, fired at the end of `exhaustiveRetry`),
//     the router marks it (`PlayerStateStore.fallbackVideoId`) and reopens it in the
//     WKWebView-based TOS embed. TOS is the last resort: its fatal errors show an
//     error state and never bounce back to AVPlayer.
// In both cases, any active mini-player for the *other* pipeline is stopped
// first — AVPlayer and TOS playback are mutually exclusive.
@MainActor
@Observable
public final class PlayerRouter {
    private let playerState: PlayerStateStore
    private let tosState: TOSPlayerStateStore

    public init(playerState: PlayerStateStore, tosState: TOSPlayerStateStore) {
        self.playerState = playerState
        self.tosState = tosState
        playerState.vm.onStreamsExhausted = { [weak self, weak playerState] video in
            guard let self, let playerState else { return }
            playerState.markFallback(videoId: video.id)
            self.open(video: video, api: playerState.vm.api)
        }
    }

    /// Open `video` in AVPlayer, or in the TOS embed when AVPlayer already
    /// exhausted its streams for it.
    /// `incognito` (#94) skips recording this video to watch history / resume
    /// position — currently only honored by the TOS pipeline; the AVPlayer
    /// pipeline's history recording isn't wired to it yet.
    public func open(video: Video, api: InnerTubeAPI, incognito: Bool = false) {
        if playerState.fallbackVideoId == video.id {
            if playerState.presentation != .hidden { playerState.stop() }
            tosState.play(video: video, api: api, incognito: incognito)
            return
        }
        if tosState.presentation != .hidden { tosState.stop() }
        playerState.play(video: video)
    }
}
