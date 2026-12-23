import XCTest

/// Harness self-check: launches the app, visits every tab, screenshots each.
final class SmokeDriver: XCTestCase {
    func testTabs() {
        let app = QA.launch()
        for tab in ["featured", "popular", "subscriptions", "account", "search"] {
            QA.tapTab(tab, in: app)
            _ = app.tabBars.firstMatch.waitForExistence(timeout: 5)
            QA.shot("tab-\(tab)")
        }
        QA.dumpTree(app, "tree-search")
        QA.log("done")
    }
}
