import XCTest

// MARK: - ClassicShellSmokeUITests
//
// Hermetic smoke test for the five-tab shell: every tab exists, each one shows its
// root screen, and Settings opens from the Account tab's gear. Identifiers mirror
// AccessibilityID in the app (the UI-test target can't import it). Feeds may be
// empty without network, so Featured and Subscriptions are checked by their
// navigation bar instead of their lists.

final class ClassicShellSmokeUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["--uitesting", "--uitesting-reset-settings"]
        app.launch()
    }

    override func tearDownWithError() throws {
        app = nil
    }

    func testFiveTabsExist() {
        for id in ["tab.featured", "tab.popular", "tab.subscriptions", "tab.account", "tab.search"] {
            XCTAssertTrue(app.tabBars.buttons[id].waitForExistence(timeout: 10), "Tab '\(id)' missing")
        }
    }

    func testEachTabShowsItsRootScreen() {
        let roots: [(tab: String, root: XCUIElement)] = [
            ("tab.popular", app.descendants(matching: .any)["popular.pager"]),
            ("tab.subscriptions", app.navigationBars["Subscriptions"]),
            ("tab.account", app.descendants(matching: .any)["account.list"]),
            ("tab.search", app.textFields["search.field"]),
            ("tab.featured", app.navigationBars["Featured"]),
        ]
        for (tab, root) in roots {
            let button = app.tabBars.buttons[tab]
            XCTAssertTrue(button.waitForExistence(timeout: 10), "Tab '\(tab)' missing")
            button.tap()
            XCTAssertTrue(root.waitForExistence(timeout: 10), "Root screen of '\(tab)' did not appear")
        }
    }

    func testSettingsOpensFromAccountGear() {
        let account = app.tabBars.buttons["tab.account"]
        XCTAssertTrue(account.waitForExistence(timeout: 10))
        account.tap()
        let gear = app.buttons["account.settingsButton"]
        XCTAssertTrue(gear.waitForExistence(timeout: 10), "Settings gear missing on the Account tab")
        gear.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10), "Settings did not open")
    }
}
