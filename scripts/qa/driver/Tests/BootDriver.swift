import XCTest

/// Taps the Home Screen icon for a cold launch. Record the boot animation
/// (docs/screenshots/boot.gif) with this:
///
///     scripts/qa/record.sh BootDriver <sim-udid> 30
///
/// The installed app must be signed (`codesign --force --deep --sign -`) and not running:
/// iOS shows a black launch screen when the signature does not validate.
final class BootDriver: XCTestCase {
    func testColdLaunchFromHomeScreen() {
        let icon = XCUIApplication(bundleIdentifier: "com.apple.springboard").icons["UncTube"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10), "UncTube icon")
        icon.tap()
        let app = XCUIApplication(bundleIdentifier: "com.void.smarttube.app")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(app.tabBars.buttons["Popular"].waitForExistence(timeout: 20), "app after boot")
        _ = app.staticTexts["none"].waitForExistence(timeout: 3)  // keeps recording through the fade
    }
}
