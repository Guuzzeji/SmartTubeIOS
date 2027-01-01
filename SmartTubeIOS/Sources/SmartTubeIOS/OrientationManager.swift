import Foundation
import OSLog
import Observation
import UIKit

private let orientationLog = Logger(subsystem: "com.void.unctube.app", category: "Orientation")

/// File-scope handler passed to `UIWindowScene.requestGeometryUpdate(_:errorHandler:)`.
/// Must live outside any `@MainActor` class so it does NOT inherit actor isolation.
/// On iOS 26+ UIKit calls this handler on a background GCD queue via `_BSActionResponder`;
/// a `@MainActor`-isolated closure would crash with `EXC_BREAKPOINT` in
/// `_swift_task_checkIsolatedSwift` / `_dispatch_assert_queue_fail`.
@Sendable
private func geometryUpdateErrorHandler(_ error: Error) {
    orientationLog.error("[OrientationManager] requestGeometryUpdate error: \(error.localizedDescription)")
}

/// The one source of truth for "is the player full screen (landscape)?".
///
/// Views read `isFullScreen`; the full screen button, a swipe down and turning the phone
/// change it. It is a singleton because UIKit asks for the supported orientations outside
/// SwiftUI (`AppDelegate`, `LandscapeAwareHostingController`), and both players share it.
///
/// Not the same as `PlayerStateStore.presentation`, which says whether the watch page is open.
@MainActor
@Observable
public final class OrientationManager {
    public static let shared = OrientationManager()

    /// Changing it also rotates the window.
    public private(set) var isFullScreen = false {
        didSet {
            guard oldValue != isFullScreen else { return }
            orientationLog.notice("[OrientationManager] isFullScreen: \(oldValue) → \(self.isFullScreen)")
            rotateWindow(isFullScreen)
        }
    }

    /// Full screen follows *turns* of the phone, not its position: only a change of this
    /// value counts. So the button works while the phone is held either way, and laying
    /// the phone flat and picking it up again changes nothing.
    @ObservationIgnored private var deviceIsLandscape = false
    @ObservationIgnored private let rotateWindow: @MainActor (Bool) -> Void

    init(rotateWindow: @escaping @MainActor (Bool) -> Void = OrientationManager.rotateWindow) {
        self.rotateWindow = rotateWindow
    }

    /// Every page is portrait; full screen is landscape, either way up.
    public var supportedOrientations: UIInterfaceOrientationMask {
        isFullScreen ? .landscape : .portrait
    }

    // MARK: - Actions

    /// A player came on screen.
    func playerAppeared(deviceIsLandscape: Bool, startFullScreen: Bool = false) {
        self.deviceIsLandscape = deviceIsLandscape
        isFullScreen = deviceIsLandscape || startFullScreen
    }

    func playerDisappeared() {
        isFullScreen = false
    }

    func toggleFullScreen() {
        isFullScreen.toggle()
    }

    /// The phone was turned: sideways enters full screen, upright leaves it.
    func deviceTurned(isLandscape: Bool) {
        guard isLandscape != deviceIsLandscape else { return }
        deviceIsLandscape = isLandscape
        isFullScreen = isLandscape
    }

    /// `deviceTurned` for `UIDevice.orientationDidChangeNotification`. Flat and
    /// upside-down positions say nothing about full screen.
    func deviceOrientationDidChange() {
        let orientation = UIDevice.current.orientation
        guard orientation.isLandscape || orientation == .portrait else { return }
        deviceTurned(isLandscape: orientation.isLandscape)
    }

    /// How the phone is held now. The sensor reports unknown or flat until the first
    /// notification; the window's orientation is always valid.
    static var currentDeviceIsLandscape: Bool {
        let orientation = UIDevice.current.orientation
        if orientation.isLandscape || orientation.isPortrait { return orientation.isLandscape }
        return windowScene?.effectiveGeometry.interfaceOrientation.isLandscape ?? false
    }

    // MARK: - Private helpers

    private static var windowScene: UIWindowScene? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }

    /// Tells UIKit to ask for `supportedOrientations` again, then rotates the window.
    private static func rotateWindow(fullScreen: Bool) {
        guard let scene = windowScene else {
            orientationLog.error("[OrientationManager] rotateWindow — no UIWindowScene found")
            return
        }
        let window = scene.windows.first(where: { $0.rootViewController != nil }) ?? scene.windows.first
        var controller = window?.rootViewController
        controller?.setNeedsUpdateOfSupportedInterfaceOrientations()
        while let presented = controller?.presentedViewController { controller = presented }
        controller?.setNeedsUpdateOfSupportedInterfaceOrientations()

        Task { @MainActor in
            // Brief yield so UIKit processes setNeedsUpdateOfSupportedInterfaceOrientations
            // before requestGeometryUpdate consults the updated mask.
            try? await Task.sleep(for: .milliseconds(50))
            scene.requestGeometryUpdate(
                .iOS(interfaceOrientations: fullScreen ? .landscape : .portrait),
                errorHandler: geometryUpdateErrorHandler)
        }
    }
}
