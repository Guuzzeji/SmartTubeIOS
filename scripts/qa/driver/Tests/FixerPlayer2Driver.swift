import XCTest

/// fixer-player2: QA-053, QA-068, QA-069 repros.
final class FixerPlayer2Driver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    static let historyVideo = "RgKAFK5djSk"

    /// Labels Google's device page uses, in the order the flow shows them.
    static let googleButtons = ["Continue", "Connect", "Next", "Allow", "Confirm", "Yes"]
    static let accountLabels = ["Spooder Man", "5lh8dl440f@gmail.com"]

    /// Walks Google's device page in Safari. Returns true on the success page.
    static func driveGoogle(_ s: XCUIApplication, prefix: String) -> Bool {
        _ = s.wait(for: .runningForeground, timeout: 15)
        for step in 0..<14 {
            _ = s.webViews.firstMatch.waitForExistence(timeout: 15)
            // Let the page settle: wait for any button or a success text.
            _ = s.webViews.buttons.firstMatch.waitForExistence(timeout: 10)
            QA.shot("\(prefix)-safari-\(step)")
            QA.dumpTree(s, "\(prefix)-safari-\(step)")
            let web = s.webViews.firstMatch
            if web.secureTextFields.firstMatch.exists {
                QA.log("PASSWORD REQUESTED; stopping")
                return false
            }
            let texts = web.staticTexts
            if texts["Success!"].exists
                || texts.matching(
                    NSPredicate(
                        format:
                            "label CONTAINS[c] 'you can return' OR label CONTAINS[c] 'connected' OR label CONTAINS[c] 'Success'"
                    )
                ).firstMatch.exists
            {
                QA.log("google success at step \(step)")
                return true
            }
            var tapped = false
            // Account chooser: links labelled "Spooder Man 5lh8dl440f@gmail.com".
            let acct = web.links.matching(NSPredicate(format: "label BEGINSWITH %@", accountLabels[0])).firstMatch
            if acct.exists && acct.isHittable {
                QA.log("tap account link '\(acct.label)'")
                acct.tap()
                tapped = true
            }
            if !tapped {
                for b in googleButtons {
                    let btn = web.buttons[b].firstMatch
                    if btn.exists && btn.isHittable {
                        QA.log("tap safari button \(b)")
                        btn.tap()
                        tapped = true
                        break
                    }
                }
            }
            if !tapped {
                QA.log("nothing to tap at step \(step); buttons: \(web.buttons.allElementsBoundByIndex.map(\.label)); waiting for the page")
                // Slow page load: wait for a known button, then retry this loop.
                let known = web.buttons.matching(NSPredicate(format: "label IN %@", googleButtons)).firstMatch
                if !known.waitForExistence(timeout: 30) && step > 6 { return false }
            }
        }
        return false
    }

    /// Signs the sim in (recipe from ExplorerSigninDriver.testSignIn). Never types a password.
    func testSignIn() {
        let app = QA.launch(["--uitesting-tab=account"])
        if QA.element("account.header", in: app).waitForExistence(timeout: 10) {
            QA.log("already signed in")
            return
        }
        guard QA.tap("account.signIn", in: app) else { return }
        let open = QA.element("signIn.openPageButton", in: app)
        XCTAssertTrue(open.waitForExistence(timeout: 30), "open page button")
        open.tap()
        let ok = Self.driveGoogle(QA.safari(), prefix: "053-signin")
        QA.log("google flow ok=\(ok)")
        let back = QA.attach()
        let t = QA.secondsUntilExists(QA.element("account.header", in: back), timeout: 60)
        QA.log("signed-in header after \(t)s")
        QA.shot("053-signed-in")
    }

    /// QA-053: play signed in for > 30 s (one checkpoint), close the player, then show
    /// m.youtube.com/feed/history in Safari.
    func testWatchHistory() {
        let app = QA.launch(["--uitesting-deeplink-video=\(Self.historyVideo)"])
        let title = QA.element("watch.title", in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 25))
        QA.shot("053-0-watch")
        // 40 s of playback without sleep: wait on a predicate that never becomes true.
        _ = QA.wait(title, "label == '__never__'", timeout: 40)
        QA.shot("053-1-after-40s")
        app.terminate()
        let s = QA.safari()
        s.launchArguments = []
        s.launch()
        s.open(URL(string: "https://m.youtube.com/feed/history")!)
        _ = s.webViews.firstMatch.waitForExistence(timeout: 20)
        _ = s.webViews.staticTexts.firstMatch.waitForExistence(timeout: 20)
        _ = QA.wait(s.webViews.firstMatch, "label == '__never__'", timeout: 8)
        QA.shot("053-2-web-history")
        QA.dumpTree(s, "053-web-history")
    }


    /// QA-053 main path: a Featured card tap (prefetched), signed in, 40 s, then web history.
    func testFeedCardHistory() {
        let app = QA.launch(["--uitesting-tab=featured"])
        guard let first = QA.firstVideoCard(in: app, timeout: 30) else { return XCTFail("no card") }
        // Let the feed's prefetch finish so the tap hits the cached (signed-out) tracking URLs.
        _ = QA.wait(first, "label == '__never__'", timeout: 60)
        let cards = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.' AND identifier != 'video.card.title'"))
            .allElementsBoundByIndex
        let watched = [first.identifier, "video.card.7TwGKheGpbc"]
        let card = cards.first { !watched.contains($0.identifier) && $0.isHittable } ?? first
        QA.log("card id=\(card.identifier) label='\(card.label)'")
        card.tap()
        let title = QA.element("watch.title", in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 25))
        QA.log("watch title='\(title.label)'")
        QA.shot("053-card-0-watch")
        _ = QA.wait(title, "label == '__never__'", timeout: 40)
        app.terminate()
        let s = QA.safari()
        s.launch()
        s.open(URL(string: "https://m.youtube.com/feed/history")!)
        _ = s.webViews.staticTexts.firstMatch.waitForExistence(timeout: 20)
        _ = QA.wait(s.webViews.firstMatch, "label == '__never__'", timeout: 8)
        QA.shot("053-card-1-web-history")
    }

    /// QA-068: watch page > channel row. The mini player must settle in its corner at
    /// its own size (220 pt default), not sit over the channel page mid-transition.
    func testChannelRowMiniPlayer() {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"], signOut: true)
        let row = QA.element("watch.channelRow", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 25))
        _ = QA.wait(row, "isEnabled == true", timeout: 15)
        QA.shot("068-0-watch")
        row.tap()
        let mini = QA.element("miniPlayer.bar", in: app)
        XCTAssertTrue(mini.waitForExistence(timeout: 10), "mini player")
        QA.log("mini frame right after tap \(mini.frame)")
        _ = app.staticTexts.matching(identifier: "video.card.title").firstMatch.waitForExistence(timeout: 20)
        QA.shot("068-1-channel")
        QA.log("mini frame after channel loaded \(mini.frame)")
        // The window is the stored `miniPlayer.width` (220 pt unless pinched); 340 pt is the
        // pinch maximum an earlier explorer run persisted on this sim (the QA-068 "card").
        app.swipeUp()
        QA.shot("068-2-channel-scrolled")
        QA.log("mini frame after scroll \(mini.frame)")
        XCTAssertLessThan(mini.frame.width, 260, "QA-068 mini player stuck large")
        QA.dumpTree(app, "068-tree")
    }

    /// QA-069: deep link to an unavailable video.
    func testUnavailableTitle() {
        let app = QA.launch(["--uitesting-deeplink-video=jfKfPfyJRdk"], signOut: true)
        let title = QA.element("watch.title", in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 25))
        _ = QA.wait(title, "label != 'jfKfPfyJRdk'", timeout: 30)
        QA.shot("069-unavailable")
        QA.log("title='\(title.label)'")
        XCTAssertNotEqual(title.label, "jfKfPfyJRdk", "QA-069 raw id as title")
        QA.dumpTree(app, "069-tree")
    }
}
