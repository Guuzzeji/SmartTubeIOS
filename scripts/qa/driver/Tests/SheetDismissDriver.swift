import XCTest

/// Every sheet has a grabber, no Done or Cancel button, and closes by swiping down.
/// The search filter sheet is the exception: it keeps Cancel and Apply.
final class SheetDismissDriver: XCTestCase {
    private func check(_ name: String, in app: XCUIApplication) {
        XCTAssertTrue(QA.sheetGrabber(in: app).waitForExistence(timeout: 15), "\(name): grabber")
        XCTAssertFalse(app.buttons["Cancel"].exists, "\(name): Cancel button")
        XCTAssertFalse(app.navigationBars.buttons["Done"].exists, "\(name): Done button")
        QA.shot("sheet-\(name)")
        XCTAssertTrue(QA.closeSheet(in: app), "\(name): closes")
    }

    private func openWatch(_ id: String = "dQw4w9WgXcQ") -> XCUIApplication {
        let app = QA.launch(["--uitesting-deeplink-video=\(id)"])
        XCTAssertTrue(QA.element("watch.page", in: app).waitForExistence(timeout: 30), "watch page")
        return app
    }

    func testWatchSheets() {
        let app = openWatch()
        QA.tap("watch.description", in: app, timeout: 20)
        check("description", in: app)
        QA.tap("watch.commentsRow", in: app, timeout: 20)
        check("comments", in: app)

        // Large and scrolled: the list scrolls back first, the grabber still closes it.
        QA.tap("watch.commentsRow", in: app)
        XCTAssertTrue(QA.element("watch.commentsSheet", in: app).waitForExistence(timeout: 10))
        app.swipeUp()
        app.swipeUp()
        check("comments-scrolled", in: app)
    }

    /// Scrolls the chip row until `id` is on screen, then taps it. `isHittable` throws for
    /// chips that are far off screen, so this compares frames.
    private func tapChip(_ id: String, in app: XCUIApplication) -> Bool {
        let chip = QA.element(id, in: app)
        guard chip.waitForExistence(timeout: 20) else { return false }
        let row = app.buttons["Comments"].firstMatch.frame.midY / app.frame.height
        for _ in 0..<5 where chip.frame.maxX > app.frame.width || chip.frame.minX < 0 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: row))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: row)))
        }
        chip.tap()
        return true
    }

    func testChaptersSheet() {
        let app = openWatch("eWRfhZUzrAc")
        XCTAssertTrue(tapChip("watch.chapters", in: app), "chapters chip")
        check("chapters", in: app)
    }

    func testLandscape() {
        let app = openWatch()
        defer { XCUIDevice.shared.orientation = .portrait }
        QA.tap("watch.commentsRow", in: app, timeout: 20)
        XCTAssertTrue(QA.sheetGrabber(in: app).waitForExistence(timeout: 10))
        XCUIDevice.shared.orientation = .landscapeLeft
        let rotated = NSPredicate { _, _ in app.frame.width > app.frame.height }
        wait(for: [XCTNSPredicateExpectation(predicate: rotated, object: nil)], timeout: 10)
        QA.shot("sheet-landscape")
        // iOS hides the grabber of a full-height landscape sheet; drag from its title bar.
        let bar = app.navigationBars["Comments"].firstMatch
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(QA.wait(bar, "exists == false", timeout: 5), "closes in landscape")
    }

    func testSaveSheet() {
        let app = openWatch()
        guard tapChip("watch.playlistButton", in: app) else { return QA.log("SKIPPED save: signed out") }
        _ = app.cells.firstMatch.waitForExistence(timeout: 20)
        check("save", in: app)
    }

    func testAccountSheets() {
        let app = QA.launch(["--uitesting-tab=account"])
        guard QA.tap("account.header", in: app) else { return QA.log("SKIPPED accounts: signed out") }
        check("accounts", in: app)
        let feed = QA.launch(["--uitesting-tab=featured"])
        QA.tap("feed.accountButton", in: feed)
        check("accounts-avatar", in: feed)
    }

    func testSignInSheet() {
        let app = QA.launch(["--uitesting-tab=account"], signOut: true)
        XCTAssertTrue(QA.tap("account.signIn", in: app), "sign in button")
        _ = QA.element("signIn.openPageButton", in: app).waitForExistence(timeout: 20)
        check("signin", in: app)
    }

    func testSearchFiltersKeepButtons() {
        let app = QA.launch(["--uitesting-tab=search"])
        let field = QA.element("search.field", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        QA.type("swift\n", into: field, in: app)
        XCTAssertTrue(QA.tap("search.filterButton", in: app, timeout: 20), "filter button")
        XCTAssertTrue(app.buttons["Apply"].waitForExistence(timeout: 5), "Apply")
        QA.shot("sheet-filters")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(QA.wait(app.buttons["Apply"], "exists == false", timeout: 5), "Cancel closes")
    }
}
