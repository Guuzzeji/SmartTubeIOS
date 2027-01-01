import XCTest

/// Every page is portrait-only; only the watch page may rotate to landscape.
final class PortraitLockDriver: XCTestCase {
    private func waitRotated(_ app: XCUIApplication, landscape: Bool, timeout: TimeInterval) -> Bool {
        let predicate = NSPredicate { _, _ in (app.frame.width > app.frame.height) == landscape }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: nil)
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    func testFeedStaysPortraitWatchPageRotates() {
        let app = QA.launch(["--uitesting-tab=featured"])
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))

        // Feed: rotating the device must not rotate the interface.
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertFalse(waitRotated(app, landscape: true, timeout: 4), "feed rotated to landscape")
        QA.shot("feed-locked-portrait")
        XCUIDevice.shared.orientation = .portrait

        // Watch page: rotating the device rotates the interface.
        QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"])
        let title = QA.element("player.titleLabel", in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 30), "player.titleLabel")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(waitRotated(app, landscape: true, timeout: 10), "watch page did not rotate")
        QA.shot("watch-landscape")

        // Back to portrait on the device; watch page follows.
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(waitRotated(app, landscape: false, timeout: 10), "watch page did not return to portrait")
    }
}
