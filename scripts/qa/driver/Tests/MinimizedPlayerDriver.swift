import XCTest

/// Minimizing: audio only docks to the tab bar, a video floats above it.
final class MinimizedPlayerDriver: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func open() -> XCUIApplication {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"], slow: false, signOut: true)
        XCTAssertTrue(QA.element("watch.upNext", in: app).waitForExistence(timeout: 20))
        return app
    }

    private func toggleAudioOnly(_ app: XCUIApplication) {
        // The options are at the end of the chip row.
        let more = QA.element("player.moreButton", in: app)
        let screen = app.windows.firstMatch.frame
        for _ in 0..<4 where more.frame.isEmpty || more.frame.maxX > screen.width {
            let y = QA.element("watch.commentsRow", in: app).frame.midY / screen.height
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: y))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: y)))
        }
        more.tap()
        QA.tap("player.moreMenu.audioOnlyRow", in: app, timeout: 5)
    }

    private func point(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    private func settledFrame(_ mini: XCUIElement) -> CGRect {
        var last = CGRect.zero
        _ = XCTWaiter().wait(
            for: [
                XCTNSPredicateExpectation(
                    predicate: NSPredicate { _, _ in
                        defer { last = mini.frame }
                        return mini.frame == last
                    }, object: nil)
            ], timeout: 4)
        return mini.frame
    }

    func testFloatingPlayer() {
        let app = open()
        let screen = app.windows.firstMatch.frame.size
        let mini = QA.element("miniPlayer.bar", in: app)
        XCTAssertFalse(QA.element("player.backButton", in: app).exists, "no minimize button")

        // A short pull lets go of nothing; a long one minimizes.
        point(app, 120, 150).press(
            forDuration: 0.05, thenDragTo: point(app, 120, 220), withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertFalse(mini.waitForExistence(timeout: 2), "a short pull goes back")
        QA.minimize(app)
        XCTAssertTrue(mini.waitForExistence(timeout: 5), "a long pull minimizes")
        // The corner is remembered between launches: start from the right one.
        var right = settledFrame(mini)
        if right.midX < screen.width / 2 {
            point(app, right.midX, right.midY)
                .press(forDuration: 0.05, thenDragTo: point(app, screen.width - 90, right.midY))
            right = settledFrame(mini)
        }
        QA.log("right corner \(right)")

        // Left, then up: it stays where it is dropped.
        let grab = point(app, right.midX, right.midY)
        grab.press(
            forDuration: 0.05, thenDragTo: point(app, 90, right.midY), withVelocity: .default, thenHoldForDuration: 0.1)
        let left = settledFrame(mini)
        QA.log("left corner \(left)")
        XCTAssertLessThan(left.midX, screen.width / 2)
        point(app, left.midX, left.midY).press(forDuration: 0.05, thenDragTo: point(app, left.midX, 150))
        let top = settledFrame(mini)
        XCTAssertLessThan(top.midY, 300, "stays where it is dropped")
        XCTAssertEqual(top.minX, left.minX, accuracy: 30)
        QA.shot("mini-placed-top")
        // Reopened from up there and minimized again, it starts at the bottom.
        mini.tap()
        XCTAssertTrue(QA.element("watch.page", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(QA.wait(mini, "exists == false", timeout: 3))
        QA.minimize(app)
        XCTAssertEqual(settledFrame(mini).minY, right.minY, accuracy: 1, "minimizes to the bottom")

        // A fast flick across the screen moves it over there; it does not close.
        point(app, left.midX, left.midY)
            .press(
                forDuration: 0.02, thenDragTo: point(app, screen.width * 0.7, left.midY), withVelocity: .fast,
                thenHoldForDuration: 0)
        XCTAssertTrue(mini.exists, "a flick to the other side keeps it")
        XCTAssertGreaterThan(settledFrame(mini).midX, screen.width / 2)
        // A slow push against the edge does not close either.
        grab.press(
            forDuration: 0.05, thenDragTo: point(app, right.midX + 70, right.midY), withVelocity: .slow,
            thenHoldForDuration: 0.2)
        XCTAssertTrue(mini.exists, "a nudge at the edge keeps it")
        XCTAssertEqual(settledFrame(mini).minX, right.minX, accuracy: 1)
        QA.shot("mini-floating")
    }

    /// Tap reopens; minimize again; dragged off the screen it closes.
    func testReopenThenClose() {
        let app = open()
        let mini = QA.element("miniPlayer.bar", in: app)
        QA.minimize(app)
        XCTAssertTrue(mini.waitForExistence(timeout: 5))
        _ = settledFrame(mini)
        mini.tap()
        XCTAssertTrue(QA.element("watch.page", in: app).waitForExistence(timeout: 5), "tap reopens")
        XCTAssertTrue(QA.wait(mini, "exists == false", timeout: 3))
        QA.minimize(app)
        XCTAssertTrue(mini.waitForExistence(timeout: 5))
        _ = settledFrame(mini)
        QA.closeMini(app)
        XCTAssertTrue(QA.wait(mini, "exists == false", timeout: 5), "off the screen closes it")
    }

    func testAudioOnlyDocks() {
        let app = open()
        toggleAudioOnly(app)
        addTeardownBlock { @MainActor in
            // The setting is saved: leave the simulator as it was.
            let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"], slow: false, signOut: true)
            _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 20)
            if QA.element("player.audioOnlyOverlay", in: app).exists { self.toggleAudioOnly(app) }
        }
        XCTAssertTrue(QA.element("player.audioOnlyOverlay", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(QA.element("player.pipButton", in: app).exists, "no Picture in Picture for audio")
        QA.minimize(app)
        let playPause = QA.element("audioPlayer.miniPlayer.playPauseButton", in: app)
        XCTAssertTrue(playPause.waitForExistence(timeout: 5), "docked bar")
        XCTAssertFalse(QA.element("miniPlayer.bar", in: app).exists, "no floating window")
        QA.shot("mini-audio-docked")
        XCTAssertTrue(QA.wait(playPause, "label == 'Pause'", timeout: 10), "still playing")
        playPause.tap()
        XCTAssertTrue(QA.wait(playPause, "label == 'Play'", timeout: 3))
        playPause.tap()
        XCTAssertTrue(QA.wait(playPause, "label == 'Pause'", timeout: 3))
        // Background: the sound goes on.
        XCUIDevice.shared.press(.home)
        QA.shot("mini-audio-background")
        app.activate()
        XCTAssertTrue(QA.wait(playPause, "label == 'Pause'", timeout: 5), "played on in the background")
        QA.element("audioPlayer.miniPlayer.expandButton", in: app).tap()
        XCTAssertTrue(QA.element("watch.page", in: app).waitForExistence(timeout: 5), "tap reopens")
        QA.minimize(app)
        XCTAssertTrue(playPause.waitForExistence(timeout: 5))
        QA.element("audioPlayer.miniPlayer.closeButton", in: app).tap()
        XCTAssertTrue(QA.wait(playPause, "exists == false", timeout: 5), "close stops it")
    }
}
