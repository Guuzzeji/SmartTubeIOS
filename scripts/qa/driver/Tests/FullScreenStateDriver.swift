import XCTest

/// Full screen state: the button, the minimize controls, the swipe down and the options menu.
final class FullScreenStateDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private func open() -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"], slow: false, signOut: true)
        XCTAssertTrue(QA.element("watch.upNext", in: app).waitForExistence(timeout: 20))
        return app
    }

    private func showControls(_ app: XCUIApplication) {
        let play = QA.element("player.playPauseButton", in: app)
        if !play.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap() }
        XCTAssertTrue(play.waitForExistence(timeout: 5), "controls")
    }

    /// The window and the button must agree.
    private func expect(fullScreen: Bool, _ app: XCUIApplication, _ step: String) {
        let window = app.windows.firstMatch
        let turned = NSPredicate { _, _ in (window.frame.width > window.frame.height) == fullScreen }
        let done = XCTWaiter().wait(
            for: [XCTNSPredicateExpectation(predicate: turned, object: nil)], timeout: 6)
        XCTAssertEqual(done, .completed, "\(step): window")
        showControls(app)
        let label = QA.element("player.landscapeLockButton", in: app).label
        XCTAssertEqual(label, fullScreen ? "Exit full screen" : "Full screen", step)
        XCTAssertEqual(QA.element("player.backButton", in: app).exists, !fullScreen, "\(step): minimize")
        QA.log("\(step): window=\(window.frame.size) button=\(label)")
    }

    func testRotationThenButton() {
        let app = open()
        XCUIDevice.shared.orientation = .landscapeLeft
        expect(fullScreen: true, app, "turned sideways")
        QA.shot("fs-1-rotated")
        QA.tap("player.landscapeLockButton", in: app, timeout: 3)
        expect(fullScreen: false, app, "button, phone still sideways")
        XCUIDevice.shared.orientation = .portrait
        XCUIDevice.shared.orientation = .landscapeRight
        expect(fullScreen: true, app, "turned the other way")
        XCUIDevice.shared.orientation = .portrait
        expect(fullScreen: false, app, "upright")
        QA.shot("fs-2-portrait")
    }

    func testButtonThenSwipeDown() {
        let app = open()
        showControls(app)
        QA.tap("player.landscapeLockButton", in: app, timeout: 3)
        expect(fullScreen: true, app, "button, phone upright")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8)))
        expect(fullScreen: false, app, "swipe down")
        XCTAssertTrue(QA.element("watch.page", in: app).exists, "the watch page stays")
    }

    func testMenuStaysOpenAndFills() {
        let app = open()
        XCUIDevice.shared.orientation = .landscapeLeft
        expect(fullScreen: true, app, "turned sideways")
        QA.tap("player.moreButton", in: app, timeout: 3)
        let row = QA.element("player.moreMenu.fillScreenRow", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 3), "menu open")
        // Longer than the 6 s auto-hide.
        guard !QA.wait(row, "exists == false", timeout: 9) else { return XCTFail("the menu closed by itself") }
        QA.shot("fs-3-menu")
        row.tap()
        XCTAssertTrue(QA.wait(row, "exists == false", timeout: 5), "the row reacts to a tap")
        // Once it closes, the controls hide again by themselves.
        XCTAssertTrue(
            QA.wait(QA.element("player.playPauseButton", in: app), "exists == false", timeout: 9), "auto-hide resumes")
        QA.shot("fs-4-filled")
        showControls(app)
        QA.tap("player.moreButton", in: app, timeout: 3)
        XCTAssertTrue(row.waitForExistence(timeout: 3) && row.isSelected, "Fill screen is checked")
        // Every opening counts, not only the first.
        guard !QA.wait(row, "exists == false", timeout: 8) else { return XCTFail("the menu closed by itself (2)") }
        QA.shot("fs-5-menu-filled")
        row.tap()
    }
}
