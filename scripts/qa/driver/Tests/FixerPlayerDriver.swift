import XCTest

final class FixerPlayerDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    /// QA-037: a second deep link while the first video is full screen must load it.
    func testSecondDeepLinkWhileFullScreen() {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"], signOut: true)
        let title = QA.element("player.titleLabel", in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 30), "first watch page never appeared")
        XCTAssertTrue(QA.wait(title, "label != 'dQw4w9WgXcQ' AND label != ''", timeout: 30), "first title never loaded")
        let firstTitle = title.label
        QA.log("first title=\(firstTitle)")
        QA.shot("037-1-first")

        app.open(URL(string: "smarttube://video/9bZkp7q19f0")!)
        let loaded = QA.wait(
            title, "label != 'dQw4w9WgXcQ' AND label != '9bZkp7q19f0' AND label != '\(firstTitle)'", timeout: 30)
        QA.log("second title=\(title.label) loaded=\(loaded)")
        QA.shot("037-2-second")
        let retry = QA.element("player.retryButton", in: app)
        let banner = app.otherElements["player.errorBanner"].firstMatch
        QA.log("retryButton=\(retry.exists) errorBanner(other)=\(banner.exists)")
        if retry.exists || !loaded { QA.dumpTree(app, "037-tree") }
        XCTAssertTrue(loaded, "second video title never replaced the raw id")
        XCTAssertFalse(retry.exists, "Try again shown after second deep link")
        XCTAssertFalse(banner.exists, "player.errorBanner shown after second deep link")
    }

    // MARK: - QA-039 Background play setting

    private func currentSeconds(_ app: XCUIApplication) -> Int {
        let play = QA.element("player.playPauseButton", in: app)
        if !play.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap() }
        _ = play.waitForExistence(timeout: 5)
        let parts = QA.element("player.currentTimeLabel", in: app).label.split(separator: ":").compactMap { Int($0) }
        return parts.reduce(0) { $0 * 60 + $1 }
    }

    /// Seconds of playback that elapse during 12 s in the background.
    private func backgroundDelta(_ app: XCUIApplication, _ name: String) -> Int {
        let title = QA.element("player.titleLabel", in: app)
        XCTAssertTrue(QA.wait(title, "label != 'dQw4w9WgXcQ' AND label != ''", timeout: 30), "video never loaded")
        let time = QA.element("player.currentTimeLabel", in: app)
        _ = currentSeconds(app)
        XCTAssertTrue(QA.wait(time, "label != '0:00'", timeout: 20), "playback never started")
        let before = currentSeconds(app)
        XCUIDevice.shared.press(.home)
        _ = XCTWaiter().wait(for: [XCTestExpectation(description: "background")], timeout: 12)
        app.activate()
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        let after = currentSeconds(app)
        QA.shot(name)
        QA.log("\(name): before=\(before) after=\(after) delta=\(after - before)")
        return after - before
    }

    func testBackgroundPlayOff() {
        var app = QA.launch(["--uitesting-tab=account", "--uitesting-reset-settings"], signOut: true)
        QA.tap("account.settingsButton", in: app)
        let toggle = app.switches["Background play"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertTrue(QA.wait(toggle, "value == '0'", timeout: 5), "Background play did not turn off")
        app.terminate()
        app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"], signOut: true)
        let delta = backgroundDelta(app, "039-bg-off")
        XCTAssertLessThanOrEqual(delta, 2, "playback kept running in the background with Background play off")
        app.terminate()
        app = QA.launch(["--uitesting-tab=account"], signOut: true)
        QA.tap("account.settingsButton", in: app)
        if app.switches["Background play"].waitForExistence(timeout: 10), app.switches["Background play"].value as? String == "0" {
            app.switches["Background play"].coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        }
        QA.log("restored Background play=\(app.switches["Background play"].value ?? "")")
    }

    func testBackgroundPlayOn() {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ", "--uitesting-reset-settings"], signOut: true)
        let delta = backgroundDelta(app, "039-bg-on")
        XCTAssertGreaterThanOrEqual(delta, 10, "playback stopped in the background with Background play on")
    }

    /// QA-038: the error overlay is one `player.errorBanner` element and keeps the retry id.
    func testErrorBannerIdentifier() {
        let app = QA.launch(
            ["--uitesting-deeplink-video=AAAAAAAAAAA", "--uitesting-force-stream-method=qa038-unknown"], signOut: true)
        let banner = app.otherElements["player.errorBanner"].firstMatch
        let found = banner.waitForExistence(timeout: 30)
        QA.shot("038-banner")
        QA.dumpTree(app, "038-tree")
        XCTAssertTrue(found, "player.errorBanner container not found")
        XCTAssertTrue(app.buttons["player.retryButton"].exists, "player.retryButton not found")
    }
}
