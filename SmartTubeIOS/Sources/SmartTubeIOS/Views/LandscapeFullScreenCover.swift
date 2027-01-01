import OSLog
import SmartTubeIOSCore
import SwiftUI
import UIKit

private let landscapeLog = Logger(subsystem: "com.void.unctube.app", category: "Orientation")

// MARK: - FullScreenPlayerDismissible

/// Conformed to by both PlayerStateStore (AVPlayer) and TOSPlayerStateStore (TOS),
/// letting LandscapePresenter wire up the same imperative-dismiss-hook pattern for
/// either pipeline without referencing the other's concrete type.
///
/// `dismissPlayerAction` is set by LandscapePresenter's coordinator when this store's
/// full-screen player is presented, and fired by minimize()/stop() with `animated` so
/// the cover is dismissed in the same run loop turn as the state change.
@MainActor
protocol FullScreenPlayerDismissible: AnyObject {
    var dismissPlayerAction: ((Bool) -> Void)? { get set }
}

extension PlayerStateStore: FullScreenPlayerDismissible {}
extension TOSPlayerStateStore: FullScreenPlayerDismissible {}

// MARK: - LandscapeAwareHostingController

/// UIHostingController whose supportedInterfaceOrientations follow the player's full
/// screen state (`OrientationManager`). This replaces SwiftUI's
/// internal PresentationHostingController (which hard-locks to portrait) so that UIKit
/// accepts requestGeometryUpdate(.landscape) and honours physical device rotations
/// while the player is on screen.
final class LandscapeAwareHostingController: UIHostingController<AnyView> {
    var onDismiss: (() -> Void)?

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        OrientationManager.shared.supportedOrientations
    }

    /// The watch page puts a black strip behind the status bar, so its text is white.
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed {
            landscapeLog.notice(
                "[LandscapeAwareHostingController] viewDidDisappear isBeingDismissed=true — calling onDismiss")
            onDismiss?()
        }
    }
}

// MARK: - landscapePlayerCover modifier

extension View {
    /// Drop-in replacement for `.fullScreenCover(item:content:)` when presenting
    /// the watch page (or the TOS player). Hosts the content in a `LandscapeAwareHostingController`
    /// so UIKit can rotate the window to landscape while the player is active.
    func landscapePlayerCover<Item: Identifiable & Hashable, Content: View>(
        item: Binding<Item?>,
        dismissStore: any FullScreenPlayerDismissible,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        self.background(
            LandscapePresenter(item: item, dismissStore: dismissStore, content: { AnyView(content($0)) })
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
        )
    }
}

// MARK: - LandscapePresenter (UIViewControllerRepresentable)

private struct LandscapePresenter<Item: Identifiable & Hashable>: UIViewControllerRepresentable {
    @Binding var item: Item?
    /// The presentation store for THIS cover (PlayerStateStore for the AVPlayer cover,
    /// TOSPlayerStateStore for the TOS cover). Wired up imperatively below so
    /// minimize()/stop() can dismiss the hosted VC directly — see
    /// FullScreenPlayerDismissible's doc comment.
    let dismissStore: any FullScreenPlayerDismissible
    let content: (Item) -> AnyView

    // Capture the env objects that PlayerView (and anything it hosts) needs.
    @Environment(SettingsStore.self) private var store
    @Environment(AuthService.self) private var authService
    @Environment(PlayerStateStore.self) private var playerState
    // TOSPlayerView (presented via the tosFullScreenBinding cover) reads this from
    // the environment — without it, UIHostingController's fresh view hierarchy has
    // no ancestor providing TOSPlayerStateStore and `tosState.vm!` force-unwrap path
    // crashes with "No Observable object of type TOSPlayerStateStore found".
    @Environment(TOSPlayerStateStore.self) private var tosState
    // The watch page's rows (VideoRow) need these too.
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(\.innerTubeAPI) private var api

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIViewController {
        let vc = UIViewController()
        vc.view.backgroundColor = .clear
        vc.view.isUserInteractionEnabled = false
        return vc
    }

    func updateUIViewController(_ vc: UIViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.latestItem = item
        coordinator.capturedPlayerState = playerState
        coordinator.capturedDismissStore = dismissStore
        // Wrap the content with the environment objects so the new UIHostingController
        // root gets the same env as the parent SwiftUI tree.
        let capturedStore = store
        let capturedAuth = authService
        let capturedPlayerState = playerState
        let capturedTosState = tosState
        let capturedRouter = playerRouter
        let capturedAPI = api
        coordinator.contentBuilder = { [content] item in
            AnyView(
                content(item)
                    .environment(capturedStore)
                    .environment(capturedAuth)
                    .environment(capturedPlayerState)
                    .environment(capturedTosState)
                    .environment(capturedRouter)
                    .environment(\.innerTubeAPI, capturedAPI)
            )
        }
        coordinator.latestBinding = _item

        // Defer UIKit presentation to the next run-loop tick to avoid calling
        // UIKit presentation APIs during a SwiftUI layout/update pass.
        // Capture the generation so stale tasks queued before an onDismiss are no-ops.
        let capturedGen = coordinator.presentationGeneration
        Task { @MainActor in
            guard coordinator.presentationGeneration == capturedGen else { return }
            // Dismiss path: sync() doesn't use `root` when latestItem is nil — the dismiss
            // is done via the stored hostedVC reference.
            if coordinator.latestItem == nil {
                coordinator.sync(root: UIViewController())
                return
            }
            guard let window = vc.view.window,
                let root = window.rootViewController
            else {
                landscapeLog.notice(
                    "[LandscapePresenter] updateUIViewController — item non-nil but vc.view.window is nil, skipping sync"
                )
                return
            }
            coordinator.sync(root: root)
        }
    }

    // MARK: Coordinator

    @MainActor
    final class Coordinator {
        var latestItem: Item?
        var contentBuilder: ((Item) -> AnyView)?
        var latestBinding: Binding<Item?>?
        var capturedPlayerState: PlayerStateStore?
        var capturedDismissStore: (any FullScreenPlayerDismissible)?
        var hostedVC: LandscapeAwareHostingController?
        var presentedID: AnyHashable?
        /// A sync that arrives mid-transition is replayed when the transition ends, so a
        /// tap during the previous cover's dismiss animation still opens the player.
        var isTransitioning = false {
            didSet {
                guard !isTransitioning, let root = pendingRoot else { return }
                pendingRoot = nil
                sync(root: root)
            }
        }
        private var pendingRoot: UIViewController?
        /// Incremented on dismiss; Tasks capture the value at creation and abort if it changed.
        var presentationGeneration = 0

        func sync(root: UIViewController) {

            guard !isTransitioning else {
                pendingRoot = root
                return
            }

            if let currentItem = latestItem {
                // Already presenting this exact item — nothing to do.
                guard presentedID != AnyHashable(currentItem.id) else { return }
                guard let contentBuilder else { return }

                isTransitioning = true

                func doPresent() {
                    // Walk to the topmost presenter that is NOT being dismissed
                    // BEFORE creating the new VC, so an abort leaves hostedVC/presentedID
                    // intact and prevents immediate re-presentation.
                    var top = root
                    while let p = top.presentedViewController, !p.isBeingDismissed { top = p }
                    // Bail if the top VC is unavailable or still has a child being dismissed.
                    // Keep presentedID unchanged so subsequent Tasks see the same item ID
                    // and short-circuit; onDismiss will clear everything when the
                    // in-flight dismiss animation completes.
                    guard top.view.window != nil,
                        !top.isBeingDismissed,
                        top.presentedViewController == nil
                    else {
                        landscapeLog.notice("[LandscapePresenter] doPresent — top VC not available, aborting")
                        self.isTransitioning = false
                        return
                    }

                    let watchPage = self.capturedDismissStore as? PlayerStateStore
                    // Grows out of the mini player by itself.
                    let animated = !(watchPage?.isExpanding ?? false)
                    let hc = LandscapeAwareHostingController(rootView: contentBuilder(currentItem))
                    // Over, not replacing: .fullScreen detaches the tab shell from the
                    // window while the cover is up, and SwiftUI updates made in that state
                    // (the mini player appearing on minimize) were never rendered, so the
                    // mini player stayed invisible or black until the next state change.
                    hc.modalPresentationStyle = .overFullScreen
                    hc.modalPresentationCapturesStatusBarAppearance = true
                    // Avoid a white flash during the presentation animation, before
                    // the hosted SwiftUI content's own black background renders.
                    hc.view.backgroundColor = animated ? .black : .clear
                    hc.onDismiss = { [weak self] in
                        landscapeLog.notice("[LandscapePresenter] onDismiss — clearing binding and hosted VC")
                        // Invalidate all Tasks queued before this dismiss fires.
                        self?.presentationGeneration += 1
                        self?.latestItem = nil
                        self?.latestBinding?.wrappedValue = nil
                        self?.capturedDismissStore?.dismissPlayerAction = nil
                        self?.hostedVC = nil
                        self?.presentedID = nil
                        self?.isTransitioning = false
                    }
                    self.hostedVC = hc
                    self.presentedID = AnyHashable(currentItem.id)
                    // Register imperative dismiss hook so minimize()/stop() dismiss the VC
                    // in the same turn as the state change.
                    self.capturedDismissStore?.dismissPlayerAction = { [weak hc, weak self] animated in
                        guard let hc, !hc.isBeingDismissed,
                            hc.presentingViewController != nil
                        else { return }
                        landscapeLog.notice("[LandscapePresenter] dismissPlayerAction fired — dismissing")
                        self?.isTransitioning = true
                        hc.dismiss(animated: animated) { [weak self] in
                            self?.isTransitioning = false
                        }
                    }
                    landscapeLog.notice(
                        "[LandscapePresenter] presenting LandscapeAwareHostingController from \(type(of: top))")
                    top.present(hc, animated: animated) { [weak self, weak hc] in
                        // The watch page draws its own background and fades it while it is
                        // pulled down, to show the app behind it.
                        if watchPage != nil { hc?.view.backgroundColor = .clear }
                        self?.isTransitioning = false
                    }
                }

                if let existing = hostedVC, existing.presentingViewController != nil {
                    landscapeLog.notice("[LandscapePresenter] dismissing existing VC before presenting new")
                    // Its onDismiss would clear latestItem and minimize the new video.
                    existing.onDismiss = nil
                    existing.dismiss(animated: false) { doPresent() }
                } else {
                    doPresent()
                }

            } else {
                // item == nil — dismiss the hosted VC if still on screen.
                guard let hc = hostedVC else {
                    presentedID = nil
                    return
                }
                guard !hc.isBeingDismissed else { return }
                guard hc.presentingViewController != nil else {
                    hostedVC = nil
                    presentedID = nil
                    return
                }
                landscapeLog.notice("[LandscapePresenter] item nil — dismissing LandscapeAwareHostingController")
                isTransitioning = true
                hostedVC = nil
                presentedID = nil
                hc.dismiss(animated: false) { [weak self] in
                    self?.isTransitioning = false
                }
            }
        }
    }
}
