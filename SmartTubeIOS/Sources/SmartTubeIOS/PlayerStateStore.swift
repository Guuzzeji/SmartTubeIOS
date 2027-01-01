import AVFoundation
import AVKit
import OSLog
import Observation
import SmartTubeIOSCore
import UIKit

private let storeLog = Logger(subsystem: "com.void.unctube.app", category: "PlayerStateStore")

// MARK: - PersistentPlayerHostView

/// A UIView that owns an AVPlayerLayer for the lifetime of the app.
/// Its reference lives in PlayerStateStore, so the layer — and the AVPlayer
/// connection — survive PlayerView dismiss/re-present cycles (mini-player).
///
/// Embed it as a subview in full-screen and mini-player contexts.
/// UIView.addSubview automatically removes it from the previous parent,
/// so no explicit removeFromSuperview is needed when transplanting.
final class PersistentPlayerHostView: UIView {

    /// The player layer is the view's backing layer. A manually added sublayer whose
    /// frame is set in layoutSubviews gets CoreAnimation's implicit 0.25 s frame
    /// animation on every transplant, so the video visibly zoomed inside the mini
    /// player window after minimizing. The backing layer follows UIView's rules.
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    var videoGravity: AVLayerVideoGravity {
        get { playerLayer.videoGravity }
        set { playerLayer.videoGravity = newValue }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }
}

// MARK: - PlayerStateStore

/// Centralised iOS playback state for the in-app mini-player.
///
/// Owns the single `PlaybackViewModel` and `PersistentPlayerHostView` so they
/// survive PlayerView presentation/dismiss cycles. Injected as an environment
/// object at the `AppEntry` level; accessed via `@Environment(PlayerStateStore.self)`.
@MainActor
@Observable
public final class PlayerStateStore {

    // MARK: - Presentation state

    public enum Presentation: Equatable {
        case hidden
        case miniPlayer
        /// The watch page is open, in portrait or full screen (`OrientationManager.isFullScreen`).
        case watchPage
    }

    public private(set) var presentation: Presentation = .hidden {
        didSet { if presentation != .watchPage { isWatchPageAtRest = false } }
    }

    /// The watch page's cover has finished opening and is not closing.
    private(set) var isWatchPageAtRest = false

    /// Called by the cover's presenter when its animation ends.
    func didPresentWatchPage() { isWatchPageAtRest = presentation == .watchPage }

    /// Minimized with a picture: the window that floats over the app.
    var isVideoFloating: Bool { presentation == .miniPlayer && !vm.isAudioOnlyMode }
    /// Minimized without one: the bar on the tab bar.
    var isAudioDocked: Bool { presentation == .miniPlayer && vm.isAudioOnlyMode }

    /// The watch page is about to grow out of the minimized player instead of sliding up.
    private(set) var isExpanding = false

    /// Where the user put the floating player, in the tab shell's safe area. Nil until it is
    /// moved: every time the watch page minimizes, it starts in a bottom corner again.
    var miniPlayerOrigin: CGPoint?

    func didExpand() {
        isExpanding = false
        miniPlayerOrigin = nil
    }

    /// The video that is currently loaded or playing. Non-nil when presentation != .hidden.
    private(set) var currentVideo: Video? = nil

    /// The video whose frames the AVPlayer is actually rendering.
    ///
    /// During a load (`vm.isLoading == true`), `currentVideo` has already been updated to
    /// the newly selected video but `AVPlayerItem` may not be ready yet — the player layer
    /// is still showing the previous video's frames. `playingVideo` resolves this by
    /// returning the last-confirmed playing video while the new one is loading, so the
    /// MiniPlayer label stays in sync with the visual content.
    ///
    /// - When idle (`isLoading == false`): equals `currentVideo`.
    /// - When loading (`isLoading == true`) and there is a previous video: equals that
    ///   video (last entry in `vm.history` — pushed onto the stack just before the new
    ///   video starts loading).
    /// - When loading the very first video ever (history is empty): returns `nil` (the
    ///   MiniPlayer is hidden during a first-play full-screen open, so this is harmless).
    var playingVideo: Video? {
        vm.isLoading ? vm.history.last : (vm.currentVideo ?? currentVideo)
    }

    // MARK: - Imperative dismiss hook

    /// Set by LandscapePresenter's coordinator when a full-screen player is presented.
    /// Fired imperatively by minimize() / stop() so the cover goes away in the same
    /// run loop turn as the state change. The argument is `animated`: minimize passes
    /// false (the page has already shrunk into the mini player), stop slides down.
    var dismissPlayerAction: ((Bool) -> Void)?

    // MARK: - Owned objects

    /// The single PlaybackViewModel for the app. Lives for the app's lifetime.
    public let vm: PlaybackViewModel

    /// The UIView that owns the AVPlayerLayer. Never deallocated; transplanted
    /// between full-screen and mini-player containers via UIView.addSubview.
    let playerHostView: PersistentPlayerHostView

    // MARK: - Per-video TOS fallback (ADR-0010)

    /// Set when every AVPlayer stream source failed for this video. `PlayerRouter`
    /// opens it in the TOS embed instead. Overwritten by the next exhausted video.
    public private(set) var fallbackVideoId: String?

    public func markFallback(videoId: String) {
        storeLog.notice("[PlayerStateStore] markFallback — videoId=\(videoId)")
        fallbackVideoId = videoId
    }

    // MARK: - Picture in Picture

    /// Owned here, not by PlayerView, and bound to the persistent host layer, so it
    /// survives minimizing: PiP also starts automatically from the mini player.
    private(set) var pipController: AVPictureInPictureController?
    private var pipDelegate: PiPDelegate?
    public private(set) var isPiPActive = false

    /// Audio only has no picture to show: leaving the app just keeps the sound playing.
    var allowsPiP: Bool { !vm.isAudioOnlyMode }

    /// Applies `allowsPiP`. Call when it changes.
    func updatePiP() {
        pipController?.canStartPictureInPictureAutomaticallyFromInline = allowsPiP
        if !allowsPiP, isPiPActive { pipController?.stopPictureInPicture() }
    }

    /// Creates the PiP controller once the player has a playing item (it stays inert
    /// if created before). Idempotent.
    func setUpPiPIfNeeded() {
        guard pipController == nil else { return }
        let pip = AVPictureInPictureController(playerLayer: playerHostView.playerLayer)
        let delegate = PiPDelegate(
            onActiveChange: { [weak self] active in self?.isPiPActive = active },
            onDidStart: { [weak self] in self?.vm.updateNowPlayingInfo() }
        )
        pip?.delegate = delegate
        pipDelegate = delegate
        pipController = pip
        updatePiP()
    }

    // MARK: - Init

    public init(api: InnerTubeAPI) {
        let vm = PlaybackViewModel(api: api)
        self.vm = vm
        let hostView = PersistentPlayerHostView()
        hostView.playerLayer.player = vm.player
        self.playerHostView = hostView
    }

    // MARK: - Actions

    /// Load `video` (if not already loaded) and present the full-screen player.
    public func play(video: Video) {
        storeLog.notice(
            "[PlayerStateStore] play — id=\(video.id) currentPresentation=\(String(describing: self.presentation))")
        // Stamp intended_video_id immediately — before load() runs and before the
        // breadcrumb buffer can fill. Comparing with active_video_id in a report
        // reveals prefetch-race / wrong-card-tap scenarios.
        // Also reload when:
        //   1. Different video — always load
        //   2. No current item — item was cleared by stop() (legacy path)
        //   3. Not playing — item is parked (fix12 park path): stop() keeps the
        //      AVPlayerItem alive but pauses and sets isPlaying=false. On re-tap,
        //      call load() so the park fast-path in PlaybackViewModel resumes it.
        if vm.currentVideoId != video.id || vm.player.currentItem == nil || !vm.isPlaying {
            vm.load(video: video)
        }
        currentVideo = video
        presentation = .watchPage
        storeLog.notice("[PlayerStateStore] play — presentation set to .watchPage")
    }

    /// Collapse the full-screen player to the mini-player bar. Playback continues.
    public func minimize() {
        storeLog.notice("[PlayerStateStore] minimize — currentPresentation=\(String(describing: self.presentation))")
        presentation = .miniPlayer
        let action = dismissPlayerAction
        dismissPlayerAction = nil
        storeLog.notice(
            "[PlayerStateStore] minimize — presentation set to .miniPlayer, dismissPlayerAction=\(action != nil)")
        action?(false)
    }

    /// Expand the mini-player back to full-screen.
    func expand() {
        storeLog.notice("[PlayerStateStore] expand — currentPresentation=\(String(describing: self.presentation))")
        isExpanding = true
        presentation = .watchPage
        storeLog.notice("[PlayerStateStore] expand — presentation set to .watchPage")
    }

    /// Stop playback completely and hide the player UI.
    func stop() {
        storeLog.notice("[PlayerStateStore] stop — currentPresentation=\(String(describing: self.presentation))")
        vm.stop()
        pipController = nil
        pipDelegate = nil
        isPiPActive = false
        currentVideo = nil
        presentation = .hidden
        let action = dismissPlayerAction
        dismissPlayerAction = nil
        storeLog.notice("[PlayerStateStore] stop — presentation set to .hidden, dismissPlayerAction=\(action != nil)")
        action?(true)
    }
}
