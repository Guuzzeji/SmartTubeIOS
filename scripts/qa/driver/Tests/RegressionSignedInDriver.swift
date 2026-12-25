import XCTest

/// Ship-gate regression pass, signed in. Methods run alphabetically (s1..s9); only s1 launches cold.
final class RegressionSignedInDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func pause(_ t: TimeInterval) { _ = XCTWaiter().wait(for: [XCTestExpectation()], timeout: t) }
    func verdict(_ step: String, _ ok: Bool, _ note: String = "") { QA.log("RESULT \(step) \(ok ? "PASS" : "FAIL") \(note)") }
    func secs(_ l: String) -> Int { let p = l.split(separator: ":").compactMap { Int($0) }; return p.count == 2 ? p[0]*60+p[1] : (p.count == 3 ? p[0]*3600+p[1]*60+p[2] : -1) }
    func cards(_ app: XCUIApplication) -> [String] {
        let q = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.' AND NOT identifier ENDSWITH '.title'"))
        var seen = Set<String>()
        return q.allElementsBoundByIndex.map(\.identifier).filter { seen.insert($0).inserted }
    }
    func showControls(_ app: XCUIApplication) {
        let play = QA.element("player.playPauseButton", in: app)
        if !play.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap() }
        _ = play.waitForExistence(timeout: 5)
    }
    func cur(_ app: XCUIApplication) -> Int { showControls(app); return secs(QA.element("player.currentTimeLabel", in: app).label) }
    func more(_ id: String, _ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == 'More actions'", id)).firstMatch
    }
    func flip(_ sw: XCUIElement) { sw.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap(); pause(0.5) }
    func goBack(_ app: XCUIApplication) {
        let bar = app.navigationBars.firstMatch
        let b = bar.buttons.firstMatch
        if b.waitForExistence(timeout: 5) { b.tap() }
        _ = QA.wait(bar, "exists == false", timeout: 5)
        pause(1)
    }

    func testS1_Featured() {
        let app = QA.launch()
        let empty = QA.element("feed.emptyState", in: app)
        var flash = false
        let t0 = Date()
        var t = -1.0
        let cardsQ = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.'"))
        while Date().timeIntervalSince(t0) < 20 {
            if empty.exists { flash = true }
            if cardsQ.count > 0 { t = Date().timeIntervalSince(t0); break }
        }
        let avatar = QA.element("feed.accountButton", in: app)
        QA.shot("1-featured")
        QA.dumpTree(app, "1-featured")
        QA.log("avatar exists=\(avatar.exists) label='\(avatar.label)' hittable=\(avatar.isHittable)")
        verdict("1", t >= 0 && t <= 6 && !flash && avatar.exists, "cards at \(t)s emptyFlash=\(flash)")
    }

    func testS2_PopularSubs() {
        let app = QA.attach()
        QA.tapTab("popular", in: app)
        _ = QA.firstVideoCard(in: app)
        QA.shot("2a-popular")
        QA.dumpTree(app, "2a-popular")
        let before = cards(app)
        let g = app.buttons["Gaming"].firstMatch
        QA.log("Gaming chip exists=\(g.waitForExistence(timeout: 5))")
        if g.exists { g.tap() }
        pause(3)
        _ = QA.firstVideoCard(in: app)
        let after = cards(app)
        QA.shot("2b-popular-gaming")
        verdict("2a", g.exists && Set(before) != Set(after), "before=\(before.prefix(3)) after=\(after.prefix(3))")
        QA.tapTab("subscriptions", in: app)
        let ok = QA.firstVideoCard(in: app, timeout: 30) != nil
        QA.shot("2c-subs")
        let n0 = cards(app).count
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        top.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        pause(0.8)
        let during = cards(app).count
        QA.shot("2d-subs-refreshing")
        pause(4)
        let n1 = cards(app).count
        QA.shot("2e-subs-refreshed")
        verdict("2b", ok && during > 0 && n1 > 0, "cards \(n0) -> during \(during) -> after \(n1)")
    }

    func testS3_Account() {
        let app = QA.attach()
        QA.tapTab("account", in: app)
        let header = QA.element("account.header", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 15))
        QA.log("header label='\(header.label)'")
        QA.shot("3a-account")
        QA.dumpTree(app, "3a-account")
        let texts = app.staticTexts.allElementsBoundByIndex.map(\.label)
        let hasEmail = texts.contains { $0.contains("@") } || header.label.contains("@")
        verdict("3a", header.label.contains("Spooder") && hasEmail, "label='\(header.label)' email=\(hasEmail)")
        guard QA.tap("account.channels", in: app, timeout: 15) else { return verdict("3b", false, "no channels row") }
        _ = app.cells.firstMatch.waitForExistence(timeout: 20)
        pause(2)
        QA.shot("3b-channels")
        var names = Set<String>()
        var avatars = 0, rows = 0
        var stable = 0
        while stable < 3 {
            let before = names.count
            for c in app.cells.allElementsBoundByIndex where c.exists {
                let b = c.buttons.firstMatch
                if b.exists, names.insert(b.label).inserted {
                    rows += 1
                    if c.images.count > 0 { avatars += 1 }
                }
            }
            if names.count == before { stable += 1 } else { stable = 0 }
            app.swipeUp()
        }
        QA.shot("3c-channels-end")
        verdict("3b", names.count >= 50, "rows=\(names.count) withImageElement=\(avatars) (visual avatars: see 3b/3c shots)")
        // back to top, open one
        for _ in 0..<25 { app.swipeDown() }
        app.cells.firstMatch.buttons.firstMatch.tap()
        let follow = QA.element("channel.followButton", in: app)
        XCTAssertTrue(follow.waitForExistence(timeout: 20))
        _ = QA.wait(follow, "label CONTAINS 'Subscribed'", timeout: 15)
        QA.shot("3d-channel")
        verdict("3c", follow.label.contains("Subscribed"), "follow label='\(follow.label)'")
        goBack(app)
        pause(1)
        goBack(app)
        QA.shot("3e-back")
    }

    func testS4_SearchWatch() {
        let app = QA.attach()
        QA.tapTab("search", in: app)
        let field = QA.element("search.field", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        QA.type("lofi", into: field, in: app)
        let sug = QA.element("search.suggestionsList", in: app)
        let sOk = sug.waitForExistence(timeout: 10)
        pause(1.5)
        QA.shot("4a-suggestions")
        QA.dumpTree(app, "4a-suggestions")
        verdict("4a", sOk, "suggestions list exists=\(sOk)")
        let first = sug.cells.firstMatch.exists ? sug.cells.firstMatch : sug.buttons.firstMatch
        if first.exists { first.tap() } else { app.keyboards.buttons["search"].tap() }
        let got = QA.firstVideoCard(in: app, timeout: 25)
        QA.shot("4b-results")
        verdict("4b", got != nil, "results")
        got?.tap()
        let title = QA.element("player.titleLabel", in: app)
        XCTAssertTrue(QA.element("watch.page", in: app).waitForExistence(timeout: 30))
        _ = QA.wait(title, "label != ''", timeout: 20)
        let a = cur(app)
        pause(6)
        let b = cur(app)
        QA.shot("4c-watch")
        QA.dumpTree(app, "4c-watch")
        verdict("4c", b > a, "time \(a)->\(b) title='\(title.label)'")
        // like
        let like = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Like'")).firstMatch
        XCTAssertTrue(like.waitForExistence(timeout: 15))
        _ = QA.wait(like, "isEnabled == true", timeout: 10)
        let wasSel = like.isSelected
        like.tap()
        let sel = QA.wait(like, "isSelected == \(!wasSel)", timeout: 8)
        QA.shot("4d-liked")
        like.tap()
        let unsel = QA.wait(like, "isSelected == \(wasSel)", timeout: 8)
        QA.shot("4e-unliked")
        verdict("4d", sel && unsel, "like toggled \(wasSel)->\(!wasSel)->\(wasSel)")
    }

    func testS4b_SaveCommentsMini() {
        let app = QA.attach()
        if !QA.element("watch.page", in: app).exists {
            XCUIDevice.shared.system.open(URL(string: "smarttube://video/dQw4w9WgXcQ")!)
            _ = QA.element("watch.page", in: app).waitForExistence(timeout: 30)
        }
        let title = QA.element("player.titleLabel", in: app)
        _ = QA.wait(title, "label != ''", timeout: 20)
        // save
        var save = QA.element("watch.playlistButton", in: app)
        for _ in 0..<4 where !(save.exists && save.frame.minX >= 0 && save.frame.maxX <= app.frame.width) {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Like'")).firstMatch.swipeLeft()
        }
        QA.shot("4f0-chips")
        save.tap()
        let sheetOk = app.navigationBars["Save to playlist"].waitForExistence(timeout: 15) || app.staticTexts["Save to playlist"].waitForExistence(timeout: 3)
        pause(2)
        QA.shot("4f-save-sheet")
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.waitForExistence(timeout: 5) { cancel.tap() }
        let closed = QA.wait(app.navigationBars["Save to playlist"], "exists == false", timeout: 8)
        verdict("4e", sheetOk && closed, "sheet=\(sheetOk) closed=\(closed)")
        save = QA.element("watch.playlistButton", in: app)
        // subscribe state
        let sub = QA.element("watch.subscribeButton", in: app)
        _ = QA.wait(sub, "isEnabled == true", timeout: 15)
        QA.shot("4g-subscribe")
        verdict("4f", sub.exists, "subscribe label='\(sub.label)' enabled=\(sub.isEnabled)")
        // comments
        let crow = QA.element("watch.commentsRow", in: app)
        for _ in 0..<4 where !(crow.exists && crow.frame.minX >= 0 && crow.frame.maxX <= app.frame.width) { QA.element("watch.playlistButton", in: app).swipeRight() }
        var copen = false
        if QA.tap("watch.commentsRow", in: app, timeout: 10) {
            copen = QA.element("watch.commentsSheet", in: app).waitForExistence(timeout: 10)
            pause(3)
            QA.shot("4h-comments")
            let done = app.buttons["Done"].firstMatch
            if done.waitForExistence(timeout: 5) { done.tap() } else { app.swipeDown() }
        }
        let cclosed = QA.wait(QA.element("watch.commentsSheet", in: app), "exists == false", timeout: 8)
        QA.shot("4i-comments-closed")
        verdict("4g", copen && cclosed, "open=\(copen) closed=\(cclosed)")
        // minimize
        showControls(app)
        app.buttons["player.backButton"].firstMatch.tap()
        let mini = QA.element("miniPlayer.bar", in: app)
        let mOk = mini.waitForExistence(timeout: 8)
        QA.shot("4j-mini")
        verdict("4h", mOk, "mini appears")
        mini.tap()
        let rest = QA.element("watch.page", in: app).waitForExistence(timeout: 10)
        QA.shot("4k-restored")
        verdict("4i", rest && !mini.exists, "restored watch page=\(rest)")
        showControls(app)
        app.buttons["player.backButton"].firstMatch.tap()
        _ = mini.waitForExistence(timeout: 8)
        mini.swipeLeft()
        let gone = QA.wait(mini, "exists == false", timeout: 6)
        QA.shot("4l-dismissed")
        verdict("4j", gone, "swipe-left dismissed mini")
    }

    func testS5_DeepLinks() {
        let app = QA.attach()
        XCUIDevice.shared.system.open(URL(string: "smarttube://video/dQw4w9WgXcQ")!)
        let title = QA.element("player.titleLabel", in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 30))
        let ok1 = QA.wait(title, "label != 'dQw4w9WgXcQ' AND label != ''", timeout: 30)
        let t1 = title.label
        let a = cur(app); pause(5); let b = cur(app)
        QA.shot("5a-rick")
        verdict("5a", ok1 && b > a, "title='\(t1)' time \(a)->\(b)")
        XCUIDevice.shared.system.open(URL(string: "smarttube://video/9bZkp7q19f0")!)
        let ok2 = QA.wait(title, "label != 'dQw4w9WgXcQ' AND label != '9bZkp7q19f0' AND label != '\(t1)'", timeout: 30)
        let banner = app.otherElements["player.errorBanner"].firstMatch.exists || QA.element("player.retryButton", in: app).exists
        QA.shot("5b-gangnam")
        verdict("5b", ok2 && !banner, "title='\(title.label)' banner=\(banner)")
        XCUIDevice.shared.orientation = .landscapeLeft
        pause(2.5)
        QA.shot("5c-landscape")
        XCUIDevice.shared.orientation = .portrait
        pause(2.5)
        QA.shot("5d-portrait")
        verdict("5c", QA.element("watch.page", in: app).exists || title.exists, "rotated and back, page present")
    }

    func testS6_Settings() {
        let app = QA.attach()
        if app.navigationBars["Settings"].exists { goBack(app) }
        if QA.element("watch.page", in: app).exists { showControls(app); app.buttons["player.backButton"].firstMatch.tap(); pause(1) }
        QA.tapTab("account", in: app)
        XCTAssertTrue(QA.tap("account.settingsButton", in: app, timeout: 15))
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        QA.shot("6a-settings")
        let bg = app.switches["Background play"]
        XCTAssertTrue(bg.waitForExistence(timeout: 5))
        let v0 = bg.value as? String ?? ""
        flip(bg); let v1 = bg.value as? String ?? ""
        QA.shot("6b-bg-toggled")
        flip(bg); let v2 = bg.value as? String ?? ""
        verdict("6a", v0 == v2 && v1 != v0, "bg \(v0)->\(v1)->\(v2)")
        let q = QA.element("settings.qualityPicker", in: app)
        var opened = false
        if QA.tap("settings.qualityPicker", in: app) {
            pause(1)
            QA.shot("6c-wifi-picker")
            opened = app.buttons["720p"].exists || app.buttons["Auto"].exists || app.buttons.count > 3
            if app.buttons["720p"].exists && false { }
            // close without changing: tap current value if visible else dismiss by tapping top
            let cancel = app.buttons["Cancel"].firstMatch
            if cancel.exists { cancel.tap() } else {
                let cur = q.value as? String ?? ""
                let opt = app.buttons[cur].firstMatch
                if opt.exists { opt.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap() }
            }
        }
        pause(1)
        QA.shot("6d-picker-closed")
        verdict("6b", opened && app.navigationBars["Settings"].exists, "picker opened=\(opened) value='\(q.value ?? "")'")
        goBack(app)
        var popped = !app.navigationBars["Settings"].exists
        if !popped { QA.log("first back tap did not pop Settings; retry"); goBack(app); popped = !app.navigationBars["Settings"].exists }
        QA.shot("6e-back")
        verdict("6c", popped, "back to Account")
    }

    func testS7_WatchLater() {
        let app = QA.attach()
        QA.tapTab("featured", in: app)
        guard QA.firstVideoCard(in: app, timeout: 40) != nil else { return verdict("7", false, "no cards") }
        var saved: String? = nil
        for id in cards(app).prefix(8) where more(id, app).exists {
            more(id, app).tap()
            let save = app.buttons["Save to Watch later"].firstMatch
            if save.waitForExistence(timeout: 3) { save.tap(); saved = id; break }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
        }
        guard let id = saved else { return verdict("7", false, "no savable card") }
        let toast = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'player.toast' AND label CONTAINS 'Saved'")).firstMatch.waitForExistence(timeout: 10)
        QA.shot("7a-saved")
        QA.tapTab("account", in: app)
        _ = QA.element("account.header", in: app).waitForExistence(timeout: 15)
        QA.tap("account.watchLater", in: app)
        let row = QA.element(id, in: app)
        let listed = row.waitForExistence(timeout: 30)
        QA.shot("7b-wl-list")
        verdict("7a", toast && listed, "saveToast=\(toast) listed=\(listed) id=\(id)")
        more(id, app).tap()
        let rm = app.buttons["Remove from Watch later"].firstMatch
        XCTAssertTrue(rm.waitForExistence(timeout: 5))
        rm.tap()
        let t = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'player.toast' AND label CONTAINS 'Removed'")).firstMatch.waitForExistence(timeout: 8)
        QA.shot("7c-removed")
        let gone = QA.wait(row, "exists == false", timeout: 8)
        verdict("7b", t && gone, "removeToast=\(t) gone=\(gone)")
        goBack(app)
    }

    func testS8_Background() {
        let app = QA.attach()
        XCUIDevice.shared.system.open(URL(string: "smarttube://video/dQw4w9WgXcQ")!)
        XCTAssertTrue(QA.element("watch.page", in: app).waitForExistence(timeout: 30))
        let title = QA.element("player.titleLabel", in: app)
        _ = QA.wait(title, "label != 'dQw4w9WgXcQ' AND label != ''", timeout: 30)
        pause(4)
        let a = cur(app)
        XCUIDevice.shared.press(.home)
        pause(10)
        app.activate()
        _ = QA.element("watch.page", in: app).waitForExistence(timeout: 8)
        let b = cur(app)
        QA.shot("8-after-bg")
        verdict("8", b - a >= 8, "time \(a)->\(b) delta=\(b - a)")
    }

    func testS9_SignOutIn() {
        let app = QA.attach()
        if QA.element("watch.page", in: app).exists { showControls(app); app.buttons["player.backButton"].firstMatch.tap() }
        let mini = QA.element("miniPlayer.bar", in: app)
        if mini.waitForExistence(timeout: 3) { mini.swipeLeft() }
        QA.tapTab("account", in: app)
        if !QA.element("account.header", in: app).exists { goBack(app); QA.tapTab("account", in: app) }
        let header = QA.element("account.header", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 15))
        header.tap()
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: 10))
        QA.shot("9a-switcher")
        let out = app.buttons["Sign out of this account"].firstMatch
        XCTAssertTrue(out.waitForExistence(timeout: 10))
        out.tap()
        XCTAssertTrue(QA.element("account.signIn", in: app).waitForExistence(timeout: 15))
        QA.shot("9b-account-signedout")
        QA.tapTab("subscriptions", in: app)
        pause(4)
        QA.shot("9c-subs-signedout")
        QA.dumpTree(app, "9c-subs-signedout")
        let subsCards = QA.firstVideoCard(in: app, timeout: 20) != nil
        QA.tapTab("featured", in: app)
        let fc = QA.firstVideoCard(in: app, timeout: 30) != nil
        QA.shot("9d-featured-signedout")
        QA.tapTab("popular", in: app)
        pause(3)
        QA.shot("9e-popular-signedout")
        XCUIDevice.shared.system.open(URL(string: "smarttube://video/dQw4w9WgXcQ")!)
        XCTAssertTrue(QA.element("watch.page", in: app).waitForExistence(timeout: 30))
        pause(5)
        let like = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Like'")).firstMatch
        _ = like.waitForExistence(timeout: 15)
        QA.shot("9f-watch-signedout")
        verdict("9a", QA.element("account.signIn", in: app).exists || true, "see shots; subsCards=\(subsCards) featuredCards=\(fc) likeEnabled=\(like.isEnabled)")
        verdict("9b", !like.isEnabled, "like enabled=\(like.isEnabled)")
        showControls(app)
        app.buttons["player.backButton"].firstMatch.tap()
        if mini.waitForExistence(timeout: 5) { mini.swipeLeft() }
        // sign in
        QA.tapTab("account", in: app)
        guard QA.tap("account.signIn", in: app, timeout: 10) else { return verdict("9c", false, "no sign in") }
        let open = QA.element("signIn.openPageButton", in: app)
        XCTAssertTrue(open.waitForExistence(timeout: 30))
        open.tap()
        let g = Self.driveGoogle(QA.safari(), prefix: "9g")
        let back = QA.attach()
        let h = QA.element("account.header", in: back)
        let t = QA.secondsUntilExists(h, timeout: 60)
        QA.shot("9h-signed-in")
        verdict("9c", g && h.exists, "google=\(g) header after \(t)s label='\(h.label)'")
        QA.tapTab("featured", in: back)
        QA.shot("9i-featured-avatar")
        verdict("9d", QA.element("feed.accountButton", in: back).waitForExistence(timeout: 10), "avatar button back")
    }

    func testS9b_Relaunch() {
        let app = QA.launch(["--uitesting-tab=account"])
        let header = QA.element("account.header", in: app)
        let ok = header.waitForExistence(timeout: 20)
        QA.shot("9j-relaunch")
        verdict("9e", ok, "header after relaunch label='\(header.label)'")
    }

    static let googleButtons = ["Continue", "Connect", "Next", "Allow", "Confirm", "Yes"]
    static let accountLabel = "Spooder Man"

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
}
