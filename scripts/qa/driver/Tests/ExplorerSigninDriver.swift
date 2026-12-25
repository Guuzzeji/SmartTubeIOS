import XCTest

/// explorer-signin: real Google device-code sign-in through Safari, then signed-in flows.
final class ExplorerSigninDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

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

    /// Account tab → Sign in → Open sign-in page → Google in Safari → back → signed-in card.
    func testSignIn() {
        let app = QA.launch(["--uitesting-tab=account"])
        XCTAssertTrue(QA.element("account.list", in: app).waitForExistence(timeout: 15))
        QA.shot("01-account-signed-out")
        QA.dumpTree(app, "01-account-signed-out")
        guard QA.tap("account.signIn", in: app) else { return }
        QA.shot("02-signin-loading")
        let open = QA.element("signIn.openPageButton", in: app)
        XCTAssertTrue(open.waitForExistence(timeout: 30), "open page button")
        QA.shot("03-signin-code")
        QA.dumpTree(app, "03-signin-code")
        open.tap()
        let s = QA.safari()
        let ok = Self.driveGoogle(s, prefix: "04")
        QA.log("google flow ok=\(ok)")
        let back = QA.attach()
        QA.shot("05-back-in-app")
        QA.dumpTree(back, "05-back-in-app")
        let header = QA.element("account.header", in: back)
        let t = QA.secondsUntilExists(header, timeout: 60)
        QA.log("signed-in header after \(t)s")
        QA.shot("06-signed-in")
        QA.dumpTree(back, "06-signed-in")
    }

    // MARK: - Signed-in exploration (needs the sim signed in; run testSignIn first)
    // The unsigned install cannot write the keychain, so sign-in lives only in the running
    // process: never relaunch here; attach and navigate by tab.

    /// Attaches to the running app and selects `tab` at its root (second tap pops to root).
    static func attach(tab: String) -> XCUIApplication {
        let app = QA.attach()
        QA.tapTab(tab, in: app)
        QA.tapTab(tab, in: app)
        return app
    }

    func testAccountSheet() {
        let app = Self.attach(tab: "account")
        let header = QA.element("account.header", in: app)
        let signedIn = header.waitForExistence(timeout: 15)
        QA.shot("10a-account-launch")
        QA.dumpTree(app, "10a-account-launch")
        guard signedIn else { return XCTFail("signed-in header") }
        QA.log("header label='\(header.label)' value='\(header.value ?? "")'")
        header.tap()
        _ = app.navigationBars["Accounts"].waitForExistence(timeout: 10)
        QA.shot("10-account-switcher")
        QA.dumpTree(app, "10-account-switcher")
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 5) { done.tap() }
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        QA.shot("11-account-after-done")
    }

    func testSubscriptionsFeed() {
        let app = Self.attach(tab: "subscriptions")
        let t0 = Date()
        let card = QA.firstVideoCard(in: app, timeout: 30)
        QA.log("subs first card after \(Date().timeIntervalSince(t0))s exists=\(card != nil)")
        QA.shot("20-subs-loaded")
        QA.dumpTree(app, "20-subs-loaded")
        let cards = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.'"))
        QA.log("cards before scroll \(cards.count)")
        let list = QA.element("subscriptions.list", in: app)
        for i in 0..<8 { (list.exists ? list : app).swipeUp(velocity: .fast); if i == 3 { QA.shot("21-subs-scrolled") } }
        QA.shot("22-subs-deep")
        QA.log("cards after 8 swipes \(cards.count)")
        QA.dumpTree(app, "22-subs-deep")
        QA.tapTab("subscriptions", in: app) // scroll to top
        QA.tapTab("subscriptions", in: app)
        let top = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        top.press(forDuration: 0.1, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)))
        QA.shot("23-subs-refresh")
        _ = QA.firstVideoCard(in: app, timeout: 20)
        QA.shot("24-subs-after-refresh")
    }

    func testChannelsList() {
        let app = Self.attach(tab: "account")
        guard QA.tap("account.channels", in: app, timeout: 15) else { return }
        let cell = app.cells.firstMatch
        _ = cell.waitForExistence(timeout: 20)
        QA.shot("30-channels-list")
        QA.dumpTree(app, "30-channels-list")
        QA.log("channel rows \(app.cells.count)")
        guard cell.exists else { return }
        QA.log("open channel '\(cell.label)'")
        cell.tap()
        let follow = QA.element("channel.followButton", in: app)
        _ = follow.waitForExistence(timeout: 20)
        _ = QA.wait(follow, "isEnabled == true", timeout: 20)
        QA.shot("31-subscribed-channel")
        QA.dumpTree(app, "31-subscribed-channel")
        QA.log("followButton label='\(follow.label)' enabled=\(follow.isEnabled)")
    }

    func testHistoryWatchLaterPlaylistsLikedFavorites() {
        let app = Self.attach(tab: "account")
        for (id, name) in [("account.history", "40-history"), ("account.watchLater", "41-watchlater"),
                           ("account.playlists", "42-playlists"), ("account.liked", "43-liked"),
                           ("account.favorites", "44-favorites")] {
            guard QA.tap(id, in: app, timeout: 15) else { continue }
            _ = QA.firstVideoCard(in: app, timeout: 15)
            QA.shot(name)
            QA.dumpTree(app, name)
            let back = app.navigationBars.buttons.firstMatch
            if back.waitForExistence(timeout: 5) { back.tap() }
            _ = QA.element(id, in: app).waitForExistence(timeout: 5)
        }
    }

    /// Checks the app (and its in-memory sign-in) survived the previous driver run.
    func testAttachProbe() {
        let app = QA.attach()
        QA.tapTab("account", in: app)
        let ok = QA.element("account.header", in: app).waitForExistence(timeout: 10)
        QA.log("attach probe signedIn=\(ok)")
        QA.shot("09-attach-probe")
    }

    static func logChip(_ el: XCUIElement, _ name: String) {
        QA.log("\(name): exists=\(el.exists) label='\(el.exists ? el.label : "")' value='\((el.exists ? el.value as? String : nil) ?? "")' enabled=\(el.exists && el.isEnabled) selected=\(el.exists && el.isSelected)")
    }

    /// Run after `simctl openurl smarttube://video/<id>`. Pass QA_STEP via the test name.
    func testWatchState() {
        let app = QA.attach()
        let page = QA.element("watch.page", in: app)
        XCTAssertTrue(page.waitForExistence(timeout: 20), "watch page")
        let sub = QA.element("watch.subscribeButton", in: app)
        _ = QA.wait(sub, "exists == true AND isEnabled == true", timeout: 15)
        QA.shot("50-watch")
        QA.dumpTree(app, "50-watch")
        Self.logChip(app.buttons["Like"].firstMatch, "like")
        Self.logChip(app.buttons["Dislike"].firstMatch, "dislike")
        Self.logChip(sub, "subscribe")
        Self.logChip(QA.element("watch.playlistButton", in: app), "save")
        Self.logChip(QA.element("watch.commentsRow", in: app), "comments")
    }

    func testWatchTapLike() {
        let app = QA.attach()
        let like = app.buttons["Like"].firstMatch
        XCTAssertTrue(like.waitForExistence(timeout: 15))
        Self.logChip(like, "like-before")
        like.tap()
        _ = QA.wait(like, "isSelected == true", timeout: 5)
        Self.logChip(like, "like-after")
        QA.shot("51-watch-liked")
        QA.dumpTree(app, "51-watch-liked")
    }

    func testWatchSaveAndComments() {
        let app = QA.attach()
        guard QA.tap("watch.commentsRow", in: app) else { return }
        let sheet = QA.element("watch.commentsSheet", in: app)
        _ = sheet.waitForExistence(timeout: 10)
        _ = app.buttons.matching(NSPredicate(format: "label CONTAINS 'repl'")).firstMatch.waitForExistence(timeout: 15)
        QA.shot("53-comments")
        QA.dumpTree(app, "53-comments")
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 5) { done.tap() }
        let save = QA.element("watch.playlistButton", in: app)
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        app.buttons["Comments"].firstMatch.swipeLeft()
        app.buttons["Comments"].firstMatch.swipeLeft()
        QA.shot("52a-chips-scrolled")
        save.tap()
        _ = app.cells.firstMatch.waitForExistence(timeout: 15)
        QA.shot("52-save-sheet")
        QA.dumpTree(app, "52-save-sheet")
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.waitForExistence(timeout: 5) { cancel.tap() }
    }

    /// Logs every row of Account > Channels.
    func testChannelsNames() {
        let app = Self.attach(tab: "account")
        guard QA.tap("account.channels", in: app, timeout: 15) else { return }
        _ = app.cells.firstMatch.waitForExistence(timeout: 20)
        app.cells.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
        _ = app.cells.firstMatch.waitForExistence(timeout: 20)
        QA.shot("32a-channels-after-pull")
        var names = Set<String>()
        for _ in 0..<6 {
            for c in app.cells.allElementsBoundByIndex { let b = c.buttons.firstMatch; if b.exists { names.insert(b.label) } }
            app.swipeUp()
        }
        QA.log("channels(\(names.count)): \(names.sorted())")
        QA.shot("32-channels-end")
    }

    func testWatchTapSubscribe() {
        let app = QA.attach()
        let sub = QA.element("watch.subscribeButton", in: app)
        XCTAssertTrue(sub.waitForExistence(timeout: 15))
        Self.logChip(sub, "sub-before")
        let wasSubscribed = sub.label.contains("Subscribed")
        sub.tap()
        if wasSubscribed {
            let un = app.buttons["Unsubscribe"].firstMatch
            if un.waitForExistence(timeout: 5) { un.tap() }
        }
        _ = QA.wait(sub, wasSubscribed ? "label CONTAINS 'Subscribe' AND NOT label CONTAINS 'Subscribed'" : "label CONTAINS 'Subscribed'", timeout: 10)
        Self.logChip(sub, "sub-after")
        QA.shot("54-watch-sub-toggled")
    }

    /// Minimises the watch page.
    func testWatchClose() {
        let app = QA.attach()
        let back = QA.element("player.backButton", in: app)
        if !back.waitForExistence(timeout: 3) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        }
        if back.waitForExistence(timeout: 5) { back.tap() }
        _ = QA.element("miniPlayer.bar", in: app).waitForExistence(timeout: 5)
        QA.shot("55-watch-closed")
    }

    /// Save chip must already be on screen.
    func testWatchSaveSheet() {
        let app = QA.attach()
        guard QA.tap("watch.playlistButton", in: app) else { return }
        _ = app.cells.firstMatch.waitForExistence(timeout: 15)
        QA.shot("52-save-sheet")
        QA.dumpTree(app, "52-save-sheet")
        QA.log("save sheet cells: \(app.cells.allElementsBoundByIndex.map(\.label))")
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.waitForExistence(timeout: 5) { cancel.tap() }
    }

    func testSaveToWatchLater() {
        let app = QA.attach()
        guard QA.tap("watch.playlistButton", in: app) else { return }
        let wl = app.buttons["Watch Later"].firstMatch
        XCTAssertTrue(wl.waitForExistence(timeout: 15))
        wl.tap()
        QA.shot("56-after-save-tap")
        let gone = QA.wait(app.navigationBars["Copy to Playlist"], "exists == false", timeout: 10)
        QA.log("save sheet dismissed=\(gone)")
        QA.shot("57-after-save")
        QA.dumpTree(app, "57-after-save")
    }

    /// Account > Watch later: is `dQw4w9WgXcQ` there; then remove it via the row menu.
    func testWatchLaterRemove() {
        let app = Self.attach(tab: "account")
        guard QA.tap("account.watchLater", in: app, timeout: 15) else { return }
        _ = QA.firstVideoCard(in: app, timeout: 20)
        let card = app.buttons.matching(NSPredicate(format: "identifier IN %@", ["video.card.dQw4w9WgXcQ", "video.card.yPYZpwSpKmA"]))
        QA.log("WL contains saved video: \(card.count > 0)")
        QA.shot("58-watchlater")
        let more = card.matching(NSPredicate(format: "label == 'More actions'")).firstMatch
        guard more.exists else { return }
        more.tap()
        let remove = app.buttons["Remove from Watch later"].firstMatch
        QA.shot("58a-wl-menu")
        guard remove.waitForExistence(timeout: 5) else { QA.dumpTree(app, "58a-wl-menu"); return }
        remove.tap()
        let ok = QA.wait(card.firstMatch, "exists == false", timeout: 10)
        QA.log("removed from WL ui=\(ok)")
        QA.shot("59-wl-after-remove")
    }

    // MARK: - Sign-out and signed-out sign-in edge cases (attach, no relaunch)

    func testSignOut() {
        let app = Self.attach(tab: "account")
        guard QA.tap("account.header", in: app, timeout: 15) else { return }
        let out = app.buttons["Sign out of this account"].firstMatch
        XCTAssertTrue(out.waitForExistence(timeout: 10))
        out.tap()
        QA.shot("70-after-signout-tap")
        QA.shot("71a-sheet-after-signout")
        QA.dumpTree(app, "71a-sheet-after-signout")
        testSignedOutTour()
    }

    func testSignedOutTour() {
        let app = QA.attach()
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 3) { QA.log("switcher sheet still up after sign out; tapping Done"); done.tap() }
        QA.tapTab("account", in: app)
        let signIn = QA.element("account.signIn", in: app)
        QA.log("signed-out header=\(signIn.waitForExistence(timeout: 10))")
        QA.shot("71-account-signed-out")
        QA.dumpTree(app, "71-account-signed-out")
        QA.tapTab("subscriptions", in: app)
        _ = QA.element("feed.emptyState", in: app).waitForExistence(timeout: 10)
        QA.shot("72-subs-signed-out")
        QA.dumpTree(app, "72-subs-signed-out")
        QA.tapTab("featured", in: app)
        _ = QA.firstVideoCard(in: app, timeout: 20)
        QA.shot("73-featured-signed-out")
        QA.tapTab("account", in: app)
        if QA.tap("account.channels", in: app) {
            _ = app.cells.firstMatch.waitForExistence(timeout: 10)
            QA.shot("74-channels-signed-out")
            QA.log("channels rows signed out \(app.cells.count)")
        }
    }

    /// Opens the sign-in sheet (signed out), backgrounds the app, returns, cancels, reopens.
    func testSignInBackgroundAndCancel() {
        let app = Self.attach(tab: "account")
        guard QA.tap("account.signIn", in: app, timeout: 10) else { return }
        let open = QA.element("signIn.openPageButton", in: app)
        XCTAssertTrue(open.waitForExistence(timeout: 30))
        let code1 = UIPasteboard.general.string
        QA.shot("80-sheet")
        XCUIDevice.shared.press(.home)
        _ = app.wait(for: .runningBackgroundSuspended, timeout: 10)
        app.activate()
        _ = open.waitForExistence(timeout: 10)
        QA.shot("81-sheet-after-background")
        QA.log("open button after background exists=\(open.exists)")
        let cancel = app.buttons["Cancel"].firstMatch
        cancel.tap()
        QA.log("sheet dismissed=\(QA.wait(open, "exists == false", timeout: 5)) clipboard=\(code1 ?? "nil")")
        QA.shot("82-after-cancel")
        guard QA.tap("account.signIn", in: app, timeout: 10) else { return }
        XCTAssertTrue(open.waitForExistence(timeout: 30))
        QA.shot("83-sheet-reopened")
        app.buttons["Get a new code"].firstMatch.tap()
        _ = open.waitForExistence(timeout: 30)
        QA.shot("84-new-code")
        app.buttons["Cancel"].firstMatch.tap()
    }

    /// Declines on Google's consent page, then dismisses the error alert with Cancel.
    func testSignInDeny() {
        let app = Self.attach(tab: "account")
        guard QA.tap("account.signIn", in: app, timeout: 10) else { return }
        let open = QA.element("signIn.openPageButton", in: app)
        XCTAssertTrue(open.waitForExistence(timeout: 30))
        open.tap()
        let s = QA.safari()
        _ = s.wait(for: .runningForeground, timeout: 15)
        let web = s.webViews.firstMatch
        let cont = web.buttons["Continue"].firstMatch
        if cont.waitForExistence(timeout: 20) { cont.tap() }
        let acct = web.links.matching(NSPredicate(format: "label BEGINSWITH 'Spooder Man'")).firstMatch
        if acct.waitForExistence(timeout: 20) { acct.tap() }
        let deny = web.buttons["Cancel"].firstMatch
        XCTAssertTrue(deny.waitForExistence(timeout: 20), "Google Cancel")
        QA.shot("85-google-consent")
        deny.tap()
        _ = web.buttons.firstMatch.waitForExistence(timeout: 10)
        QA.shot("86-google-after-deny")
        let back = QA.attach()
        let alert = back.alerts.firstMatch
        let hasAlert = alert.waitForExistence(timeout: 30); QA.log("error alert=\(hasAlert) label='\(hasAlert ? alert.label : "")'")
        QA.shot("87-error-alert")
        QA.dumpTree(back, "87-error-alert")
        let cancel = alert.buttons["Cancel"].firstMatch
        if cancel.exists { cancel.tap() }
        let recovered = open.waitForExistence(timeout: 15)
        QA.log("code screen back after alert Cancel=\(recovered)")
        QA.shot("88-after-alert-cancel")
        QA.dumpTree(back, "88-after-alert-cancel")
    }

    /// Watch page signed out: like/dislike disabled, Save hidden.
    func testWatchSignedOut() {
        let app = QA.attach()
        XCTAssertTrue(QA.element("watch.page", in: app).waitForExistence(timeout: 20))
        _ = QA.wait(QA.element("watch.subscribeButton", in: app), "exists == true AND isEnabled == true", timeout: 15)
        QA.shot("75-watch-signed-out")
        Self.logChip(app.buttons["Like"].firstMatch, "like")
        Self.logChip(app.buttons["Dislike"].firstMatch, "dislike")
        Self.logChip(QA.element("watch.subscribeButton", in: app), "subscribe")
        Self.logChip(QA.element("watch.playlistButton", in: app), "save")
    }
}
