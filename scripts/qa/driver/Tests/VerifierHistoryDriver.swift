import XCTest

final class VerifierHistoryDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func secs(_ app: XCUIApplication) -> Int {
        let play = QA.element("player.playPauseButton", in: app)
        if !play.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap() }
        _ = play.waitForExistence(timeout: 5)
        let parts = QA.element("player.currentTimeLabel", in: app).label.split(separator: ":").compactMap { Int($0) }
        return parts.reduce(0) { $0 * 60 + $1 }
    }

    private func cards(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier MATCHES 'video\\.card\\.[A-Za-z0-9_-]{11}' AND label != 'More actions' AND label CONTAINS ','"))
    }

    /// Opens card #idx of the current tab, plays ~dur s, logs title and time progression.
    private func playCard(_ app: XCUIApplication, idx: Int, dur: Double, tag: String) {
        _ = QA.firstVideoCard(in: app)
        let c = cards(app).element(boundBy: idx)
        QA.log("\(tag) card label=\(c.label)")
        c.tap()
        let title = QA.element("watch.title", in: app)
        _ = title.waitForExistence(timeout: 30)
        QA.log("\(tag) title=\(title.label)")
        let t0 = secs(app)
        QA.shot("\(tag)-a")
        _ = XCTWaiter().wait(for: [XCTestExpectation()], timeout: dur)
        let t1 = secs(app)
        QA.log("\(tag) time \(t0) -> \(t1)")
        QA.shot("\(tag)-b")
    }

    private func openHistory(_ tag: String) {
        XCUIDevice.shared.system.open(URL(string: "https://m.youtube.com/feed/history")!)
        let s = QA.safari()
        _ = s.wait(for: .runningForeground, timeout: 15)
        _ = XCTWaiter().wait(for: [XCTestExpectation()], timeout: 12)
        QA.shot("\(tag)-history")
        QA.dumpTree(s, "\(tag)-history-tree")
    }

    func testFeatured() {
        let app = QA.launch()
        playCard(app, idx: 3, dur: 40, tag: "feat")
        openHistory("feat")
    }

    func testSubs() {
        let app = QA.launch()
        QA.tapTab("subscriptions", in: app)
        playCard(app, idx: 1, dur: 40, tag: "subs")
        openHistory("subs")
    }

    func testHistoryOff() {
        let app = QA.launch()
        QA.tapTab("account", in: app)
        XCTAssertTrue(QA.tap("account.settingsButton", in: app))
        let sw = app.switches["Save watch history"].firstMatch
        XCTAssertTrue(sw.waitForExistence(timeout: 10))
        QA.log("toggle before=\(sw.value ?? "?")")
        if "\(sw.value ?? "")" == "1" { sw.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }
        _ = QA.wait(sw, "value == '0'", timeout: 3)
        QA.log("toggle after=\(sw.value ?? "?")")
        QA.shot("off-settings")
        app.navigationBars.buttons.firstMatch.tap()
        QA.tapTab("featured", in: app)
        playCard(app, idx: 8, dur: 40, tag: "off")
        openHistory("off")
    }

    func testRestoreOn() {
        let app = QA.launch()
        QA.tapTab("account", in: app)
        XCTAssertTrue(QA.tap("account.settingsButton", in: app))
        let sw = app.switches["Save watch history"].firstMatch
        XCTAssertTrue(sw.waitForExistence(timeout: 10))
        if "\(sw.value ?? "")" == "0" { sw.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }
        QA.log("toggle now=\(sw.value ?? "?")")
    }

    func testUnavailable() {
        let app = QA.launch(["--uitesting-deeplink-video=jfKfPfyJRdk"])
        _ = XCTWaiter().wait(for: [XCTestExpectation()], timeout: 15)
        QA.shot("unavail")
        QA.dumpTree(app, "unavail-tree")
    }

    func testComments() {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"])
        let row = QA.element("watch.commentsRow", in: app)
        var n = 0
        while !row.exists && n < 8 { app.swipeUp(); n += 1 }
        QA.shot("cm-0")
        XCTAssertTrue(QA.tap("watch.commentsRow", in: app, timeout: 20))
        let sheet = QA.element("watch.commentsSheet", in: app)
        XCTAssertTrue(sheet.waitForExistence(timeout: 15))
        for i in 1...8 {
            app.swipeUp(velocity: .fast)
            _ = XCTWaiter().wait(for: [XCTestExpectation()], timeout: 2)
            QA.log("page \(i) spinner=\(app.activityIndicators.count) retry=\(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'retry'")).count)")
        }
        QA.shot("cm-1")
        QA.dumpTree(app, "cm-tree")
        app.buttons["Done"].firstMatch.tap()
        QA.log("sheet closed=\(QA.wait(sheet, "exists == false", timeout: 5))")
    }

    func testSignedOut() {
        let app = QA.launch(signOut: true)
        playCard(app, idx: 2, dur: 35, tag: "out")
    }
}
