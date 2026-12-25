import XCTest

final class VerifierFeedsDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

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


    static func cards(_ app: XCUIApplication) -> [XCUIElement] {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.' AND NOT identifier ENDSWITH '.title'"))
            .allElementsBoundByIndex
    }

    static func shortish(_ label: String) -> Bool {
        // label tail: "<title>, <channel>, <duration>"; flag durations that are seconds-only or 1 minute.
        let tail = label.components(separatedBy: ", ").last ?? ""
        return (tail.hasSuffix("seconds") || tail.hasSuffix("second")) && !tail.contains("minute") && !tail.contains("hour")
    }

    func searchField(_ app: XCUIApplication) -> XCUIElement {
        QA.tapTab("search", in: app)
        let f = QA.element("search.field", in: app)
        XCTAssertTrue(f.waitForExistence(timeout: 10))
        return f
    }

    // MARK: search
    func testSearch026() {
        let app = QA.launch(signOut: true)
        let field = searchField(app)
        QA.type("cat", into: field, in: app)
        let list = QA.element("search.suggestionsList", in: app)
        XCTAssertTrue(list.waitForExistence(timeout: 8), "no suggestions list")
        _ = list.buttons.firstMatch.waitForExistence(timeout: 8)
        QA.log("026 rows: \(list.buttons.allElementsBoundByIndex.map(\.label))")
        QA.shot("026-suggestions")
        let row = list.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'cat'")).firstMatch
        row.tap()
        XCTAssertNotNil(QA.firstVideoCard(in: app), "no results")
        XCTAssertTrue(QA.wait(app.keyboards.firstMatch, "exists == false", timeout: 5), "keyboard up")
        QA.shot("026-results")
    }

    func testSearch027() {
        let app = QA.launch(signOut: true)
        _ = searchField(app)
        XCTAssertTrue(QA.tap("search.browse.Gaming", in: app))
        XCTAssertNotNil(QA.firstVideoCard(in: app))
        app.buttons["Clear search"].tap()
        XCTAssertTrue(QA.element("search.browse.Music", in: app).waitForExistence(timeout: 5), "clear kept results")
        QA.shot("027-after-clear")
        XCTAssertTrue(QA.tap("search.browse.Gaming", in: app))
        XCTAssertNotNil(QA.firstVideoCard(in: app))
        QA.tapTab("search", in: app)
        XCTAssertTrue(QA.element("search.browse.Music", in: app).waitForExistence(timeout: 5), "retap kept results")
        QA.shot("027-after-retap")
    }

    func testSearch031() {
        let app = QA.launch(signOut: true)
        let field = searchField(app)
        QA.type("swift", into: field, in: app)
        app.keyboards.buttons["search"].tap()
        _ = QA.firstVideoCard(in: app)
        let clear = app.buttons["Clear search"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        QA.log("031 clear frame \(clear.frame)")
        XCTAssertGreaterThanOrEqual(min(clear.frame.width, clear.frame.height), 44)
        // tap 15pt off-centre inside the 44pt box
        clear.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 15, dy: 12)).tap()
        let remove = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove '")).firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "clear off-centre tap missed (no Browse)")
        QA.shot("031-browse")
        QA.log("031 remove frame \(remove.frame)")
        XCTAssertGreaterThanOrEqual(min(remove.frame.width, remove.frame.height), 44)
        let n = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove '")).count
        remove.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 14, dy: 12)).tap()
        QA.log("031 remove count \(n) -> after \(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove '")).count)")
        QA.shot("031-after-remove")
    }

    func testSearch033() {
        let app = QA.launch(signOut: true)
        let field = searchField(app)
        QA.type("cats", into: field, in: app)
        app.keyboards.buttons["search"].tap()
        _ = QA.firstVideoCard(in: app)
        XCTAssertTrue(QA.tap("search.filterButton", in: app))
        QA.shot("033-sheet")
        QA.dumpTree(app, "033-sheet")
        let reset = app.buttons["Reset"].firstMatch
        QA.log("033 reset exists=\(reset.exists) hittable=\(reset.exists && reset.isHittable)")
        let lh = app.buttons["Last hour"].firstMatch
        XCTAssertTrue(lh.waitForExistence(timeout: 5))
        QA.log("033 lastHour hittable=\(lh.isHittable)")
        if !lh.isHittable { app.swipeUp() }
        lh.tap()
        QA.shot("033-picked")
        app.buttons["Apply"].tap()
        XCTAssertTrue(app.staticTexts["Last hour"].waitForExistence(timeout: 5), "chip missing")
        QA.shot("033-applied")
    }

    // MARK: feeds
    func scrollScan(_ app: XCUIApplication, _ name: String) {
        var seen = Set<String>()
        for page in 0..<4 {
            for c in Self.cards(app) where seen.insert(c.identifier).inserted {
                let flag = Self.shortish(c.label) ? "  <== SHORT-ISH" : ""
                QA.log("\(name) p\(page) \(c.identifier) '\(c.label)'\(flag)")
            }
            QA.shot("\(name)-p\(page)")
            app.swipeUp()
        }
    }

    func testFeeds028() {
        let app = QA.launch(signOut: true)
        XCTAssertNotNil(QA.firstVideoCard(in: app))
        scrollScan(app, "028-featured")
        QA.tapTab("popular", in: app)
        XCTAssertTrue(QA.tap("popular.category.gaming", in: app))
        XCTAssertNotNil(QA.firstVideoCard(in: app))
        scrollScan(app, "028-gaming")
    }

    func testGamingShorts() {
        let app = QA.launch(["--uitesting-tab=popular"], signOut: true)
        XCTAssertNotNil(QA.firstVideoCard(in: app))
        XCTAssertTrue(QA.tap("popular.category.gaming", in: app))
        XCTAssertNotNil(QA.firstVideoCard(in: app))
        scrollScan(app, "028g")
    }

    func testFeeds029() {
        let app = QA.launch(["--uitesting-tab=popular"], signOut: true)
        XCTAssertNotNil(QA.firstVideoCard(in: app))
        XCTAssertTrue(app.navigationBars["Popular"].waitForExistence(timeout: 5), "title not Popular")
        for c in ["music", "gaming", "live", "sports"] { XCTAssertTrue(QA.element("popular.category.\(c)", in: app).exists, c) }
        QA.shot("029-music")
        let live = QA.element("popular.category.live", in: app)
        live.tap()
        XCTAssertTrue(QA.wait(live, "selected == true"), "live not selected")
        _ = QA.firstVideoCard(in: app)
        QA.shot("029-live")
        let l = app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.55))
        let r = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.55))
        l.press(forDuration: 0.05, thenDragTo: r)
        XCTAssertTrue(QA.wait(QA.element("popular.category.gaming", in: app), "selected == true"), "swipe did not move chip")
        QA.shot("029-swiped")
    }

    func testFeeds035() {
        let app = QA.launch(["--uitesting-tab=popular"], signOut: true)
        XCTAssertNotNil(QA.firstVideoCard(in: app))
        let t = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '·'"))
        QA.log("035 lines \(t.allElementsBoundByIndex.prefix(8).map(\.label))")
        QA.shot("035-popular")
        app.swipeUp()
        QA.shot("035-popular-2")
        QA.tapTab("featured", in: app)
        _ = QA.firstVideoCard(in: app)
        let t2 = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '·'"))
        QA.log("035 featured lines \(t2.allElementsBoundByIndex.prefix(8).map(\.label))")
        QA.shot("035-featured")
    }

    func testCold043() {
        let app = QA.launch(slow: true, signOut: true)
        let empty = QA.element("feed.emptyState", in: app)
        let appeared = empty.waitForExistence(timeout: 4)
        QA.shot("043-launch")
        XCTAssertFalse(appeared, "No videos yet seen")
        XCTAssertNotNil(QA.firstVideoCard(in: app))
    }

    func testCardMenu011() {
        let app = QA.launch(signOut: true)
        XCTAssertNotNil(QA.firstVideoCard(in: app))
        let more = app.buttons["More actions"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        QA.log("015 more frame \(more.frame)")
        XCTAssertGreaterThanOrEqual(min(more.frame.width, more.frame.height), 44)
        more.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 14, dy: 14)).tap()
        QA.shot("011-menu")
        QA.dumpTree(app, "011-menu")
        for n in ["Favorite", "Share", "Go to channel"] {
            QA.log("011 \(n) exists=\(app.buttons[n].firstMatch.waitForExistence(timeout: 3))")
        }
    }

    // MARK: signed in
    func testSignIn() {
        let app = QA.launch(["--uitesting-tab=account"])
        XCTAssertTrue(QA.element("account.list", in: app).waitForExistence(timeout: 15))
        if QA.element("account.header", in: app).exists { QA.log("already signed in"); return }
        guard QA.tap("account.signIn", in: app) else { return }
        let open = QA.element("signIn.openPageButton", in: app)
        XCTAssertTrue(open.waitForExistence(timeout: 30), "open page button")
        open.tap()
        let ok = Self.driveGoogle(QA.safari(), prefix: "si")
        QA.log("google ok=\(ok)")
        let back = QA.attach()
        let t = QA.secondsUntilExists(QA.element("account.header", in: back), timeout: 60)
        QA.log("signed-in header after \(t)s")
        QA.shot("si-signed-in")
    }

    func testRelaunchStillSignedIn() {
        let app = QA.launch(["--uitesting-tab=account"])
        let h = QA.element("account.header", in: app)
        XCTAssertTrue(h.waitForExistence(timeout: 20), "header missing after relaunch")
        QA.log("header label='\(h.label)'")
        QA.shot("relaunch-account")
    }

    func openFirstChannel(_ app: XCUIApplication, index: Int = 0) -> String {
        QA.tapTab("account", in: app)
        QA.tapTab("account", in: app)
        guard QA.tap("account.channels", in: app, timeout: 15) else { return "" }
        let cells = app.cells
        _ = cells.firstMatch.waitForExistence(timeout: 30)
        QA.shot("channels-list"); QA.dumpTree(app, "channels-list")
        let names = ["Adventure Time", "AI Search", "Aqua Teen Hunger Force"]
        let cell = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", names[index])).firstMatch
        let label = names[index]
        QA.log("open channel '\(label)'")
        cell.tap()
        return label
    }

    func testChannelSubscribed001() {
        let app = QA.launch(["--uitesting-tab=account"])
        for i in [0, 1] { if i == 1 { app.terminate(); app.launch() }
            let name = openFirstChannel(app, index: i)
            let f = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Subscribe'")).firstMatch
            XCTAssertTrue(f.waitForExistence(timeout: 20), "no follow button (immediately visible?)")
            QA.shot("001-channel-\(i)-early")
            _ = QA.wait(f, "isEnabled == true", timeout: 20)
            QA.log("001 '\(name)' follow label='\(f.label)' enabled=\(f.isEnabled) hittable=\(f.isHittable)")
            QA.shot("001-channel-\(i)")
            XCTAssertTrue(f.label.contains("Subscribed"), "pill label \(f.label)")
            // playlists from channel (neighbour)
            if i == 0 {
                for t in ["Playlists"] {
                    let b = app.buttons[t].firstMatch
                    if b.exists { b.tap(); QA.shot("001-playlists-tab") }
                }
            }
            QA.dumpTree(app, "001-tree-\(i)")
        }
    }

    func testChannelPlaylistNeighbour() {
        let app = QA.launch(["--uitesting-tab=account"])
        _ = openFirstChannel(app)
        let f = QA.element("channel.followButton", in: app)
        _ = f.waitForExistence(timeout: 20)
        QA.dumpTree(app, "pl-channel")
        let tab = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Playlists'")).firstMatch
        if !tab.exists { QA.log("playlists tab not found"); QA.shot("pl-none"); return }
        tab.tap()
        QA.shot("pl-tab")
        let cell = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Adventure Time BTS'")).firstMatch
        if cell.waitForExistence(timeout: 15) { cell.tap(); _ = QA.firstVideoCard(in: app, timeout: 20); QA.shot("pl-open"); QA.dumpTree(app, "pl-open") }
    }

    /// Open a watch page via a Subscriptions card.
    func testWatchSub() {
        let app = QA.launch(["--uitesting-tab=subscriptions"])
        let t0 = Date()
        guard let card = QA.firstVideoCard(in: app, timeout: 40) else { return XCTFail("subs no cards") }
        QA.log("subs first card \(Date().timeIntervalSince(t0))s")
        QA.shot("subs-loaded")
        QA.log("VIDEOID \(card.identifier)")
        card.tap()
        XCTAssertTrue(QA.element("watch.page", in: app).waitForExistence(timeout: 25))
        let sub = QA.element("watch.subscribeButton", in: app)
        // QA-004: exists immediately
        QA.log("004 sub exists early=\(sub.waitForExistence(timeout: 3)) label='\(sub.label)'")
        QA.shot("watch-early")
        _ = QA.wait(sub, "isEnabled == true", timeout: 20)
        QA.log("watch sub label='\(sub.label)' value='\(sub.value as? String ?? "")'")
        QA.shot("watch-sub")
        XCTAssertTrue(sub.label.contains("Subscribed"))
        sub.tap()
        QA.shot("watch-tapped")
        let dlg = app.sheets.firstMatch.exists || app.alerts.firstMatch.exists
        QA.log("confirm dialog=\(dlg)")
        if app.buttons["Unsubscribe"].firstMatch.waitForExistence(timeout: 2) { app.buttons["Unsubscribe"].firstMatch.tap() }
        _ = QA.wait(sub, "label CONTAINS 'Subscribe' AND NOT (label CONTAINS 'Subscribed')", timeout: 15)
        QA.log("after unsub label='\(sub.label)'")
        QA.shot("watch-unsub")
        let id = app.descendants(matching: .any)["watch.title"].firstMatch.label
        QA.log("title \(id)")
    }

    func testWatchReload() {
        let app = QA.attach()
        XCTAssertTrue(QA.element("watch.page", in: app).waitForExistence(timeout: 25))
        let sub = QA.element("watch.subscribeButton", in: app)
        QA.log("reload sub exists=\(sub.waitForExistence(timeout: 3)) early label='\(sub.label)'")
        QA.shot("reload-early")
        _ = QA.wait(sub, "isEnabled == true", timeout: 20)
        QA.log("reload sub settled label='\(sub.label)'")
        QA.shot("reload-settled")
    }

    func testWatchResub() {
        let app = QA.attach()
        let sub = QA.element("watch.subscribeButton", in: app)
        XCTAssertTrue(sub.waitForExistence(timeout: 25))
        _ = QA.wait(sub, "isEnabled == true", timeout: 20)
        QA.log("resub before label='\(sub.label)'")
        if !sub.label.contains("Subscribed") { sub.tap() }
        _ = QA.wait(sub, "label CONTAINS 'Subscribed'", timeout: 15)
        QA.log("resub after label='\(sub.label)'")
        QA.shot("resub-after")
    }

    func testWatchOpenFirst() {
        let app = QA.launch(["--uitesting-tab=subscriptions"])
        guard let card = QA.firstVideoCard(in: app, timeout: 40) else { return XCTFail("none") }
        QA.log("opening \(card.identifier) '\(card.label)'")
        card.tap()
        XCTAssertTrue(QA.element("watch.page", in: app).waitForExistence(timeout: 25))
        let sub = QA.element("watch.subscribeButton", in: app)
        QA.log("fresh open sub exists=\(sub.waitForExistence(timeout: 3)) early label='\(sub.label)'")
        QA.shot("fresh-early")
        _ = QA.wait(sub, "isEnabled == true", timeout: 20)
        QA.log("fresh open settled label='\(sub.label)'")
        QA.shot("fresh-settled")
    }

    func testReopenBigPicture() {
        let app = QA.launch(["--uitesting-tab=search"])
        let field = QA.element("search.field", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        QA.type("The Big Picture of Programming", into: field, in: app)
        app.keyboards.buttons["search"].tap()
        _ = QA.firstVideoCard(in: app, timeout: 30)
        let q = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.' AND label CONTAINS 'Big Picture of Programming'")).firstMatch
        for _ in 0..<8 where !q.exists { app.swipeUp() }
        XCTAssertTrue(q.exists, "card not in subs feed")
        QA.log("opening \(q.identifier)")
        q.tap()
        XCTAssertTrue(QA.element("watch.page", in: app).waitForExistence(timeout: 25))
        let sub = QA.element("watch.subscribeButton", in: app)
        QA.log("relaunch open early label='\(sub.waitForExistence(timeout: 3) ? sub.label : "-")'")
        _ = QA.wait(sub, "isEnabled == true", timeout: 20)
        QA.log("relaunch open settled label='\(sub.label)'")
        QA.shot("big-settled")
        if !sub.label.contains("Subscribed") { sub.tap() }
        _ = QA.wait(sub, "label CONTAINS 'Subscribed'", timeout: 15)
        QA.log("restored label='\(sub.label)'")
        QA.shot("big-restored")
    }

    func testReset033() {
        let app = QA.launch(signOut: true)
        let field = searchField(app)
        QA.type("cats", into: field, in: app)
        app.keyboards.buttons["search"].tap()
        _ = QA.firstVideoCard(in: app)
        XCTAssertTrue(QA.tap("search.filterButton", in: app))
        app.buttons["Rating"].firstMatch.tap()
        for _ in 0..<4 where !app.buttons["Reset"].firstMatch.isHittable { app.swipeUp() }
        QA.log("reset hittable=\(app.buttons["Reset"].firstMatch.isHittable)")
        QA.shot("reset-scrolled")
        app.buttons["Reset"].firstMatch.tap()
        QA.shot("reset-after")
    }
}
