import SwiftUI

/// Empty host so the UI-testing bundle has a target. Tests drive the installed
/// SmartTube app via `XCUIApplication(bundleIdentifier:)`.
@main
struct HostApp: App {
    var body: some Scene { WindowGroup { Text("QA driver host") } }
}
