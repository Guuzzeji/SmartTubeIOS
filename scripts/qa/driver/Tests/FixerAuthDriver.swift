import XCTest

/// fixer-auth: verifies QA-050/051/009/061/059/055/023. Sign-in recipe copied from ExplorerSigninDriver.
final class FixerAuthDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    static let googleButtons = ["Continue", "Connect", "Next", "Allow", "Confirm", "Yes"]
    static let accountLabel = "Spooder Man"

    /// Walks Google's device page in Safari. Returns true on the success page.
    static func driveGoogle(_ s: XCUIApplication, prefix: String) -> Bool {
        _ = s.wait(for: .runningForeground, timeout: 15)
        for step in 0..<14 {
            _ = s.webViews.firstMatch.waitForExistence(timeout: 15)
            _ = s.webViews.buttons.firstMatch.waitForExistence(timeout: 10)
            QA.shot("\(prefix)-safari-\(step)")
            let web = s.webViews.firstMatch
            if web.secureTextFields.firstMatch.exists {
                QA.log("PASSWORD REQUESTED; stopping")
                return false
            }
            let success = NSPredicate(
                format:
                    "label CONTAINS[c] 'you can return' OR label CONTAINS[c] 'connected' OR label CONTAINS[c] 'Success'"
            )
            if web.staticTexts.matching(success).firstMatch.exists {
                QA.log("google success at step \(step)")
                return true
            }
            var tapped = false
            let acct = web.links.matching(NSPredicate(format: "label BEGINSWITH %@", accountLabel)).firstMatch
            if acct.exists && acct.isHittable {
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
                let known = web.buttons.matching(NSPredicate(format: "label IN %@", googleButtons)).firstMatch
                if !known.waitForExistence(timeout: 30) && step > 6 { return false }
            }
        }
        return false
    }

    static func attach(tab: String) -> XCUIApplication {
        let app = QA.attach()
        QA.tapTab(tab, in: app)
        QA.tapTab(tab, in: app)
        return app
    }

    /// Signs in through Safari; return to the app as soon as Google shows success (QA-051 race).
    func testSignIn() {
        let app = QA.launch(["--uitesting-tab=account"])
        XCTAssertTrue(QA.element("account.list", in: app).waitForExistence(timeout: 15))
        if QA.element("account.header", in: app).exists { return QA.log("already signed in") }
        guard QA.tap("account.signIn", in: app) else { return }
        let open = QA.element("signIn.openPageButton", in: app)
        XCTAssertTrue(open.waitForExistence(timeout: 30), "open page button")
        open.tap()
        QA.log("google flow ok=\(Self.driveGoogle(QA.safari(), prefix: "a01"))")
        let back = QA.attach()
        let header = QA.element("account.header", in: back)
        QA.log("signed-in header after \(QA.secondsUntilExists(header, timeout: 60))s label='\(header.label)'")
        XCTAssertTrue(header.exists, "signed in")
        XCTAssertFalse(back.alerts.firstMatch.exists, "no Can't sign in alert")
        QA.shot("a02-signed-in")
        QA.dumpTree(back, "a02-signed-in")
    }

    /// QA-050: relaunch keeps the session (needs an ad-hoc signed install).
    func testRelaunchKeepsSession() {
        let app = QA.launch(["--uitesting-tab=account"])
        let header = QA.element("account.header", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 15), "header after relaunch")
        QA.log("header after relaunch label='\(header.label)'")
        QA.shot("b01-relaunch-signed-in")
    }

    /// QA-059 + QA-061: email on the header and in the switcher; signing out closes the sheet.
    func testAccountSheetAndSignOut() {
        let app = Self.attach(tab: "account")
        let header = QA.element("account.header", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 15))
        QA.log("header label='\(header.label)'")
        QA.shot("c01-header")
        header.tap()
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: 10))
        QA.shot("c02-switcher")
        QA.dumpTree(app, "c02-switcher")
        let out = app.buttons["Sign out of this account"].firstMatch
        XCTAssertTrue(out.waitForExistence(timeout: 10))
        out.tap()
        let closed = QA.wait(app.navigationBars["Accounts"], "exists == false", timeout: 10)
        QA.log("switcher closed after sign out=\(closed)")
        XCTAssertTrue(closed, "QA-061 sheet dismissed")
        XCTAssertTrue(QA.element("account.signIn", in: app).waitForExistence(timeout: 10))
        QA.shot("c03-after-signout")
    }

    /// QA-009: decline on Google, alert Cancel closes the sheet (no endless spinner).
    func testSignInDeny() {
        let app = Self.attach(tab: "account")
        guard QA.tap("account.signIn", in: app, timeout: 10) else { return }
        let open = QA.element("signIn.openPageButton", in: app)
        XCTAssertTrue(open.waitForExistence(timeout: 30))
        open.tap()
        let s = QA.safari()
        _ = s.wait(for: .runningForeground, timeout: 15)
        let web = s.webViews.firstMatch
        let deny = web.buttons["Cancel"].firstMatch
        // Continue → account chooser → (sometimes) account-or-Brand chooser → consent with Cancel.
        for _ in 0..<6 where !deny.waitForExistence(timeout: 8) {
            let acct = web.links.matching(NSPredicate(format: "label BEGINSWITH %@", Self.accountLabel)).firstMatch
            let cont = web.buttons["Continue"].firstMatch
            if acct.exists && acct.isHittable { acct.tap() } else if cont.exists && cont.isHittable { cont.tap() }
        }
        XCTAssertTrue(deny.exists, "Google Cancel")
        deny.tap()
        _ = web.buttons.firstMatch.waitForExistence(timeout: 10)
        let back = QA.attach()
        let alert = back.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 30), "error alert")
        QA.shot("d01-error-alert")
        alert.buttons["Cancel"].firstMatch.tap()
        let gone = QA.wait(back.staticTexts["Getting your sign-in code"], "exists == false", timeout: 5)
        XCTAssertTrue(QA.wait(QA.element("account.signIn", in: back), "isHittable == true", timeout: 10), "sheet dismissed")
        QA.log("spinner gone=\(gone)")
        QA.shot("d02-after-alert-cancel")
    }

    /// QA-009: swiping the sheet down stops polling; the log shows "Poll loop cancelled".
    func testSwipeDownCancels() {
        let app = Self.attach(tab: "account")
        guard QA.tap("account.signIn", in: app, timeout: 10) else { return }
        let open = QA.element("signIn.openPageButton", in: app)
        XCTAssertTrue(open.waitForExistence(timeout: 30))
        QA.shot("e01-sheet")
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        top.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        XCTAssertTrue(QA.wait(open, "exists == false", timeout: 5), "sheet swiped away")
        QA.shot("e02-swiped")
    }

    /// QA-023/055: logs Account > Channels rows (names + subtitle) after a pull to refresh.
    func testChannelsList() {
        let app = Self.attach(tab: "account")
        guard QA.tap("account.channels", in: app, timeout: 15) else { return }
        _ = app.cells.firstMatch.waitForExistence(timeout: 20)
        QA.shot("f01-channels")
        QA.dumpTree(app, "f01-channels")
        var names = Set<String>()
        for _ in 0..<12 {
            for c in app.cells.allElementsBoundByIndex {
                let b = c.buttons.firstMatch
                if b.exists { names.insert(b.label) }
            }
            app.swipeUp()
        }
        QA.log("channels(\(names.count)): \(names.sorted())")
        QA.shot("f02-channels-end")
    }

    /// QA-023: the Channels list already on screen picks up a subscribe/unsubscribe made on the watch page.
    func testChannelsListInPlace() {
        let app = QA.attach()
        XCTAssertTrue(app.navigationBars["Channels"].waitForExistence(timeout: 10), "Channels list still open")
        _ = app.cells.firstMatch.waitForExistence(timeout: 20)
        let rick = app.cells.buttons.matching(NSPredicate(format: "label == 'Rick Astley'")).firstMatch
        var found = false
        for _ in 0..<12 where !found {
            found = rick.exists
            if !found { app.swipeUp() }
        }
        QA.log("Rick Astley in open list=\(found)")
        QA.shot("h01-channels-in-place")
    }

    /// Toggles Subscribe on the open watch page (deep link first).
    func testWatchToggleSubscribe() {
        let app = QA.attach()
        let sub = QA.element("watch.subscribeButton", in: app)
        XCTAssertTrue(sub.waitForExistence(timeout: 20))
        _ = QA.wait(sub, "isEnabled == true", timeout: 15)
        let wasSubscribed = sub.label.contains("Subscribed")
        QA.log("sub before='\(sub.label)'")
        sub.tap()
        if wasSubscribed {
            let un = app.buttons["Unsubscribe"].firstMatch
            if un.waitForExistence(timeout: 5) { un.tap() }
        }
        _ = QA.wait(
            sub, wasSubscribed ? "NOT label CONTAINS 'Subscribed'" : "label CONTAINS 'Subscribed'", timeout: 10)
        QA.log("sub after='\(sub.label)'")
        QA.shot("g01-watch-sub-toggled")
        let back = QA.element("player.backButton", in: app)
        if !back.waitForExistence(timeout: 3) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        }
        if back.waitForExistence(timeout: 5) { back.tap() }
    }
}
