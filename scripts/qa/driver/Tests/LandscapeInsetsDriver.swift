import XCTest

/// Full screen (landscape) player: controls must sit inside the safe area, not under
/// the Dynamic Island or the home indicator.
final class LandscapeInsetsDriver: XCTestCase {
    func testLandscapeControlsInsideSafeArea() {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"])
        XCTAssertTrue(QA.element("player.titleLabel", in: app).waitForExistence(timeout: 30), "player.titleLabel")

        XCUIDevice.shared.orientation = .landscapeLeft
        let rotated = NSPredicate { _, _ in app.frame.width > app.frame.height }
        let rotation = XCTNSPredicateExpectation(predicate: rotated, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [rotation], timeout: 10), .completed, "rotated")

        // Controls auto-hide; tap the player until the time label is on screen, then measure at once.
        let time = QA.element("player.currentTimeLabel", in: app)
        for _ in 0..<3 where !time.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            _ = time.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(time.exists, "controls visible")
        let timeX = time.frame.minX
        QA.shot("landscape-controls")
        print("[qa] time.minX=\(timeX) width=\(app.frame.width)")
        // Dynamic Island side inset is 59pt on iPhone 17 Pro; 12pt padding sits on top of it.
        XCTAssertGreaterThanOrEqual(timeX, 59, "time label under the notch side")
        XCUIDevice.shared.orientation = .portrait
    }
}
