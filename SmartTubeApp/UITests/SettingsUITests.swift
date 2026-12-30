import XCTest

// MARK: - SettingsUITests
//
// testSignInButtonVisibleWhenSignedOut deliberately terminates and re-launches
// the app with --uitesting-sign-out, so it can't share a launch with other tests.
// Shell navigation (tabs, Settings from the Account gear) lives in
// ClassicShellSmokeUITests.

final class SettingsUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["--uitesting", "--uitesting-slow-animations", "--uitesting-reset-settings"]
        app.launch()
    }

    override func tearDownWithError() throws {
        app = nil
    }

    func testSignInButtonVisibleWhenSignedOut() throws {
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = [
            "--uitesting", "--uitesting-slow-animations", "--uitesting-reset-settings", "--uitesting-sign-out",
        ]
        app.launch()
        UITestHelpers.tapTab(named: "Settings", in: app)
        let signInPredicate = NSPredicate(
            format: "identifier == 'settings.signInButton' OR label == 'Sign in with Google'")
        let signInEl = app.descendants(matching: .any).matching(signInPredicate).firstMatch
        XCTAssertTrue(
            signInEl.waitForExistence(timeout: 5),
            "'Sign in with Google' button must be visible when the session is cleared via --uitesting-sign-out")
    }
}
