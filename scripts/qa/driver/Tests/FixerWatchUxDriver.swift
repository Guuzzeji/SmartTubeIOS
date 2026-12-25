import XCTest

/// fixer-watch-ux: QA-016/017/040/041/042/044/045/046/047/048/049 repros.
final class FixerWatchUxDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func open(_ id: String) -> XCUIApplication {
        QA.launch(["--uitesting-deeplink-video=\(id)"], signOut: true)
    }

    func showControls(_ app: XCUIApplication) {
        let play = QA.element("player.playPauseButton", in: app)
        if !play.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap() }
        _ = play.waitForExistence(timeout: 5)
    }

    func dismissMenu(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.9)).tap()
    }

    func labels(_ app: XCUIApplication, _ tag: String) {
        for e in app.buttons.allElementsBoundByIndex where e.frame.minY > 250 && e.frame.minX > 80 {
            QA.log("\(tag): '\(e.label)' id=\(e.identifier) frame=\(e.frame)")
        }
    }

    /// QA-041, QA-045, QA-049, QA-016 (watch top padding / Up next gap), QA-040, QA-047, QA-048.
    func testWatchPage() {
        let app = open("dQw4w9WgXcQ")
        XCTAssertTrue(QA.element("watch.upNext", in: app).waitForExistence(timeout: 25))
        let stats = QA.element("watch.stats", in: app)
        QA.log("stats='\(stats.label)'")
        XCTAssertFalse(stats.label.contains(".0"), "QA-041 trailing .0")
        let title = QA.element("watch.title", in: app)
        QA.log("title frame=\(title.frame)")
        QA.shot("watch-1")
        QA.dumpTree(app, "watch-1-tree")
        let cards = app.staticTexts.matching(identifier: "video.card.title").allElementsBoundByIndex
        QA.log("up next card titles=\(cards.count)")
        // Up next metadata lines (QA-049: age present).
        for t in app.staticTexts.allElementsBoundByIndex where t.label.contains("views") {
            QA.log("meta '\(t.label)' y=\(t.frame.minY)")
        }
        app.swipeUp()
        QA.shot("watch-2-upnext")
        app.swipeDown()
        QA.element("watch.commentsRow", in: app).swipeLeft()
        QA.element("player.moreButton", in: app).tap()
        QA.shot("opt-1")
        labels(app, "opt")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Speed' AND identifier != 'player.moreButton'"))
            .firstMatch.tap()
        QA.shot("sub-speed")
        labels(app, "speed")
        XCTAssertTrue(app.buttons["1.25×"].exists, "QA-040 1.25× label")
        XCTAssertTrue(app.buttons["1.75×"].exists, "QA-040 1.75× label")
        dismissMenu(app)
        let caps = QA.element("player.captionsMenu", in: app)
        if caps.waitForExistence(timeout: 5) {
            caps.tap()
            QA.shot("cap-1")
            labels(app, "cap")
            XCTAssertFalse(
                app.buttons.matching(NSPredicate(format: "label CONTAINS 'auto-generated) (auto)'")).firstMatch.exists,
                "QA-047 duplicated suffix")
            dismissMenu(app)
        }
    }

    /// QA-049: Up next metadata carries the age. Use an id not opened before so no cached next info.
    func testUpNextAge() {
        let app = open(ProcessInfo.processInfo.environment["QA_AGE_ID"] ?? "9bZkp7q19f0")
        XCTAssertTrue(QA.element("watch.upNext", in: app).waitForExistence(timeout: 25))
        _ = app.staticTexts.matching(identifier: "video.card.title").firstMatch.waitForExistence(timeout: 10)
        app.swipeUp()
        var withAge = 0
        for t in app.staticTexts.allElementsBoundByIndex where t.label.contains("views") {
            QA.log("meta '\(t.label)'")
            if t.label.contains("ago") || t.label.contains("Today") || t.label.contains(", 20") { withAge += 1 }
        }
        XCTAssertGreaterThan(withAge, 0, "QA-049 no Up next age")
        QA.shot("upnext-age")
    }

    /// QA-042: a video that cannot load shows a load-failed state, not skeletons.
    func testFailedVideo() {
        let app = open("jfKfPfyJRdk")
        let empty = QA.element("feed.emptyState", in: app)
        XCTAssertTrue(empty.waitForExistence(timeout: 30), "QA-042 load-failed state")
        QA.shot("failed-1")
        QA.dumpTree(app, "failed-tree")
    }

    /// QA-017: first Up next card highlight after the video ends with autoplay off.
    func testEndedHighlight() {
        let app = open("jNQXAC9IVRw")
        XCTAssertTrue(QA.element("watch.upNext", in: app).waitForExistence(timeout: 25))
        let toggle = QA.element("watch.autoplayToggle", in: app)
        if (toggle.value as? String) == "1" { toggle.switches.firstMatch.tap() }
        showControls(app)
        QA.element("player.progressBar", in: app).coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        _ = QA.wait(QA.element("player.playPauseButton", in: app), "label == 'Replay'", timeout: 25)
        let first = QA.element("watch.upNext", in: app)
        _ = first.waitForExistence(timeout: 5)
        QA.shot("ended-1")
        QA.dumpTree(app, "ended-tree")
    }

    /// QA-046: live transport centred.
    func testLive() {
        let app = open(ProcessInfo.processInfo.environment["QA_LIVE_ID"] ?? "4xDzrJKXOOY")
        _ = QA.element("watch.page", in: app).waitForExistence(timeout: 25)
        _ = QA.element("player.liveButton", in: app).waitForExistence(timeout: 20)
        showControls(app)
        let play = QA.element("player.playPauseButton", in: app)
        QA.log("play frame=\(play.frame) window=\(app.windows.firstMatch.frame)")
        XCTAssertEqual(play.frame.midX, app.windows.firstMatch.frame.midX, accuracy: 2, "QA-046 off-centre")
        QA.shot("live-1")
        QA.dumpTree(app, "live-tree")
    }

    /// QA-044 settings header, QA-016 sign-in margin.
    func testSettings() {
        let app = QA.launch(["--uitesting-tab=account"], signOut: true)
        QA.tap("account.settingsButton", in: app)
        _ = app.navigationBars["Settings"].waitForExistence(timeout: 5)
        app.swipeUp()
        app.swipeUp()
        QA.shot("set-scrolled")
        app.swipeDown()
        app.swipeDown()
        app.swipeDown()
        QA.tap("settings.signInButton", in: app)
        _ = app.staticTexts.firstMatch.waitForExistence(timeout: 5)
        QA.shot("signin-1")
        QA.dumpTree(app, "signin-tree")
    }

    /// QA-016: channel video gap + playlist row thumb.
    func testChannel() {
        let app = open("dQw4w9WgXcQ")
        XCTAssertTrue(QA.element("watch.channelRow", in: app).waitForExistence(timeout: 25))
        _ = QA.wait(QA.element("watch.channelRow", in: app), "isEnabled == true", timeout: 15)
        QA.element("watch.channelRow", in: app).tap()
        _ = app.staticTexts.matching(identifier: "video.card.title").firstMatch.waitForExistence(timeout: 20)
        app.swipeUp()
        QA.shot("channel-videos")
        QA.dumpTree(app, "channel-tree")
        app.swipeDown()
        let playlists = QA.element("channel.tabPicker", in: app).buttons["Playlists"]
        if playlists.waitForExistence(timeout: 5) {
            playlists.tap()
            _ = app.staticTexts["Playlist"].firstMatch.waitForExistence(timeout: 15)
            QA.shot("channel-playlists")
        }
    }
}
