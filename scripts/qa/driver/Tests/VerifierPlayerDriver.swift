import XCTest

final class VerifierPlayerDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func secs(_ app: XCUIApplication) -> Int {
        let play = QA.element("player.playPauseButton", in: app)
        if !play.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap() }
        _ = play.waitForExistence(timeout: 5)
        let parts = QA.element("player.currentTimeLabel", in: app).label.split(separator: ":").compactMap { Int($0) }
        return parts.reduce(0) { $0 * 60 + $1 }
    }

    /// QA-037 three ids + up next + neighbours.
    func testDeepLinks() {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"], signOut: true)
        let title = QA.element("player.titleLabel", in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 30))
        XCTAssertTrue(QA.wait(title, "label != 'dQw4w9WgXcQ' AND label != ''", timeout: 30))
        var last = title.label
        QA.log("t1=\(last)")
        for (n, id) in [("2", "9bZkp7q19f0"), ("3", "kJQP7kiw5Fk")] {
            app.open(URL(string: "smarttube://video/\(id)")!)
            let ok = QA.wait(title, "label != 'dQw4w9WgXcQ' AND label != '\(id)' AND label != '\(last)'", timeout: 30)
            QA.log("t\(n)=\(title.label) loaded=\(ok) retry=\(QA.element("player.retryButton", in: app).exists) banner=\(app.otherElements["player.errorBanner"].firstMatch.exists)")
            QA.shot("037-\(n)")
            XCTAssertTrue(ok)
            XCTAssertFalse(QA.element("player.retryButton", in: app).exists)
            XCTAssertFalse(app.otherElements["player.errorBanner"].firstMatch.exists)
            last = title.label
        }
        QA.dumpTree(app, "037-tree")
    }

    func testNeighbours() {
        let app = QA.launch(["--uitesting-deeplink-video=9bZkp7q19f0"], signOut: true)
        let title = QA.element("player.titleLabel", in: app)
        XCTAssertTrue(QA.wait(title, "label != '9bZkp7q19f0' AND label != ''", timeout: 40))
        let t = title.label
        QA.dumpTree(app, "n-full")
        QA.shot("n-1-full")
        // controls
        let play = QA.element("player.playPauseButton", in: app)
        if !play.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap() }
        QA.dumpTree(app, "n-controls")
        // rotate
        XCUIDevice.shared.orientation = .landscapeLeft
        _ = XCTWaiter().wait(for: [XCTestExpectation()], timeout: 2)
        QA.shot("n-2-landscape")
        QA.log("landscape title exists=\(title.exists) label=\(title.label)")
        XCUIDevice.shared.orientation = .portrait
        _ = XCTWaiter().wait(for: [XCTestExpectation()], timeout: 2)
        QA.shot("n-3-portrait")
        // minimize
        func showControls() { if !play.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap() }; _ = play.waitForExistence(timeout: 5) }
        let miniBar = QA.element("miniPlayer.bar", in: app)
        showControls()
        app.buttons["player.backButton"].firstMatch.tap()
        QA.log("mini bar appeared=\(miniBar.waitForExistence(timeout: 8))")
        QA.shot("n-4-mini")
        QA.dumpTree(app, "n-mini")
        // restore
        miniBar.tap()
        let back = title.waitForExistence(timeout: 10) && QA.wait(title, "label == '\(t)'", timeout: 10)
        QA.shot("n-5-restored")
        QA.log("restored title=\(title.exists ? title.label : "-") ok=\(back) miniGone=\(!miniBar.exists)")
        // minimize again then swipe dismiss
        showControls()
        app.buttons["player.backButton"].firstMatch.tap()
        QA.log("mini2 appeared=\(miniBar.waitForExistence(timeout: 8))")
        miniBar.swipeDown()
        QA.log("after swipeDown gone=\(QA.wait(miniBar, "exists == false", timeout: 5))")
        QA.shot("n-6-after-swipedown")
        if miniBar.exists { miniBar.swipeLeft(); QA.log("after swipeLeft gone=\(QA.wait(miniBar, "exists == false", timeout: 5))"); QA.shot("n-7-after-swipeleft") }
    }

    func testUpNext() {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"], signOut: true)
        let title = QA.element("player.titleLabel", in: app)
        XCTAssertTrue(QA.wait(title, "label != 'dQw4w9WgXcQ' AND label != ''", timeout: 40))
        let first = title.label
        QA.dumpTree(app, "un-tree")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        QA.dumpTree(app, "un-controls")
        let cards = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.' AND label CONTAINS ','"))
        let card = cards.allElementsBoundByIndex.first { $0.frame.minY > 500 && $0.frame.minY < 800 && $0.frame.width > 300 }
        XCTAssertNotNil(card, "no up-next cards")
        QA.log("tapping \(card?.identifier ?? "-") \(card?.label ?? "")")
        card?.tap()
        let ok = QA.wait(title, "label != '\(first)'", timeout: 30)
        QA.log("upnext tapped: \(first) -> \(title.label) ok=\(ok)")
        QA.shot("un-1")
        XCTAssertTrue(ok)
        XCTAssertFalse(QA.element("player.retryButton", in: app).exists)
        XCTAssertFalse(app.otherElements["player.errorBanner"].firstMatch.exists)
        let play = QA.element("player.playPauseButton", in: app)
        if !play.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap() }
        QA.log("play exists=\(play.waitForExistence(timeout: 5))")
        let cur = QA.element("player.currentTimeLabel", in: app), dur = QA.element("player.durationLabel", in: app)
        QA.dumpTree(app, "un-controls2")
        if cur.exists, dur.exists {
            let x0 = cur.frame.maxX + 5, x1 = dur.frame.minX - 5, y = cur.frame.midY
            let w = app.windows.firstMatch.frame
            let c = app.coordinate(withNormalizedOffset: .zero)
            c.withOffset(CGVector(dx: x0 + (x1 - x0) * 0.5, dy: y)).press(forDuration: 0.1, thenDragTo: c.withOffset(CGVector(dx: x0 + (x1 - x0) * 0.995, dy: y)))
            QA.log("dragged bar \(x0)-\(x1) y=\(y) win=\(w)")
        }
        let cd = QA.element("player.autoplayCountdown", in: app)
        let seen = cd.waitForExistence(timeout: 60)
        QA.log("countdown seen=\(seen)")
        QA.shot("un-2-countdown")
        let before = title.label
        let changed = QA.wait(title, "label != '\(before)'", timeout: 30)
        QA.log("autoplay advanced: \(before) -> \(title.label) changed=\(changed) banner=\(app.otherElements["player.errorBanner"].firstMatch.exists) retry=\(QA.element("player.retryButton", in: app).exists)")
        QA.shot("un-3-after")
    }

    /// Cold-launch timing: tap first Featured card.
    func testTiming() {
        let app = QA.launch([], signOut: true)
        guard let card = QA.firstVideoCard(in: app, timeout: 40) else { XCTFail("no card"); return }
        let t0 = Date()
        card.tap()
        let page = QA.element("watch.page", in: app)
        let title = QA.element("player.titleLabel", in: app)
        var tPage = -1.0, tHit = -1.0, tPlay = -1.0
        let deadline = t0.addingTimeInterval(40)
        let play = QA.element("player.playPauseButton", in: app)
        let time = QA.element("player.currentTimeLabel", in: app)
        var base: String? = nil
        var tapped = false
        while Date() < deadline {
            if tPage < 0, page.exists || title.exists { tPage = Date().timeIntervalSince(t0) }
            if tPage >= 0, !tapped, !play.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap(); tapped = true }
            if tHit < 0, play.exists, play.isHittable { tHit = Date().timeIntervalSince(t0) }
            if time.exists {
                let l = time.label
                if base == nil { base = l } else if l != base, tPlay < 0 { tPlay = Date().timeIntervalSince(t0) }
            }
            if tPlay >= 0 { break }
        }
        QA.log("TIMING page=\(tPage) hittable=\(tHit) playing=\(tPlay)")
        QA.shot("timing")
    }

    func testRepeatOpen() {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"], signOut: true)
        let title = QA.element("player.titleLabel", in: app)
        XCTAssertTrue(QA.wait(title, "label != 'dQw4w9WgXcQ' AND label != ''", timeout: 40))
        QA.log("MARK first loaded \(Date())")
        app.buttons["player.backButton"].firstMatch.tap()
        _ = QA.element("miniPlayer.bar", in: app).waitForExistence(timeout: 5)
        app.open(URL(string: "smarttube://video/dQw4w9WgXcQ")!)
        XCTAssertTrue(QA.element("player.titleLabel", in: app).waitForExistence(timeout: 20))
        QA.log("MARK repeat opened \(Date())")
        app.open(URL(string: "smarttube://video/9bZkp7q19f0")!)
        XCTAssertTrue(QA.wait(title, "label CONTAINS 'GANGNAM'", timeout: 30))
        QA.log("MARK third loaded \(Date())")
    }

    func testBackgroundOnOff() {
        // delegated to FixerPlayerDriver for the settings flow; here quick re-run is via that class
    }
}
