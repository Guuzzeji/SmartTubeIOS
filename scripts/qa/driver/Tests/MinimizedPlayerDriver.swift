import XCTest

/// Minimizing: audio only docks to the tab bar, a video floats above it.
final class MinimizedPlayerDriver: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func open() -> XCUIApplication {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"], slow: false, signOut: true)
        XCTAssertTrue(QA.element("watch.upNext", in: app).waitForExistence(timeout: 20))
        return app
    }

    private func pullDown(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.15))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7)))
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
        pullDown(app)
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
        pullDown(app)
        XCTAssertTrue(playPause.waitForExistence(timeout: 5))
        QA.element("audioPlayer.miniPlayer.closeButton", in: app).tap()
        XCTAssertTrue(QA.wait(playPause, "exists == false", timeout: 5), "close stops it")
    }
}
