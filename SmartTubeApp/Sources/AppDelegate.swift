import OSLog
import SmartTubeIOS
import UIKit

private let appDelegateLog = Logger(subsystem: "com.void.smarttube.app", category: "AppDelegate")

/// Provides the app-wide orientation mask that UIKit queries on every
/// orientation-change event. Every page is portrait-only; landscape is allowed
/// only while the watch page has gone landscape (`OrientationManager.playerIsActive`),
/// which is also when `OrientationManager` requests the geometry update.
/// Device rotation on the watch page is detected through `UIDevice` notifications,
/// which fire regardless of this mask.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        let playerIsActive = OrientationManager.shared.playerIsActive
        let mask: UIInterfaceOrientationMask = playerIsActive ? .allButUpsideDown : .portrait
        appDelegateLog.notice(
            "[AppDelegate] supportedInterfaceOrientationsFor — returning mask=\(mask.rawValue) playerIsActive=\(playerIsActive)"
        )
        return mask
    }
}
