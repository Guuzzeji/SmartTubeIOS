import XCTest

final class ExplorerFeedsDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func cardIDs(_ app: XCUIApplication) -> [String] {
        let q = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.' AND NOT identifier ENDSWITH '.title'"))
        return q.allElementsBoundByIndex.map { $0.identifier }
    }

    func testCompareFeeds() {
        let app = QA.launch(signOut: true)
        _ = QA.firstVideoCard(in: app)
        let f = cardIDs(app)
        QA.log("featured ids \(f)")
        QA.tapTab("popular", in: app)
        _ = QA.firstVideoCard(in: app)
        QA.log("popular ids \(cardIDs(app))")
        // page categories
        let pager = QA.element("popular.pager", in: app)
        for i in 1...4 {
            let c1 = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
            let c2 = app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
            c1.press(forDuration: 0.05, thenDragTo: c2)
            _ = app.staticTexts.firstMatch.waitForExistence(timeout: 2)
            QA.shot("pop-page\(i)")
            QA.log("page\(i) ids \(cardIDs(app)) titles \(app.staticTexts.allElementsBoundByIndex.prefix(2).map{$0.label})")
        }
        _ = pager
        QA.tapTab("subscriptions", in: app)
        _ = QA.firstVideoCard(in: app)
        QA.log("subs ids \(cardIDs(app))")
    }

    func testSearchFlow() {
        let app = QA.launch(signOut: true)
        QA.tapTab("search", in: app)
        QA.shot("s0")
        // browse tile
        QA.tap("search.browse.Music", in: app)
        _ = QA.firstVideoCard(in: app)
        QA.shot("s1-music-results")
        QA.dumpTree(app, "s1-results")
    }

    func testSearchTyping() {
        let app = QA.launch(signOut: true)
        QA.tapTab("search", in: app)
        let field = QA.element("search.field", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        QA.type("swift", into: field, in: app)
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
        QA.shot("t1-suggestions")
        QA.dumpTree(app, "t1-suggestions")
        app.keyboards.buttons["search"].tap()
        _ = QA.firstVideoCard(in: app)
        QA.shot("t2-results")
        // filter
        QA.tap("search.filterButton", in: app)
        QA.shot("t3-filter")
        QA.dumpTree(app, "t3-filter")
    }

    func testSearchHistoryClear() {
        let app = QA.launch(signOut: true)
        QA.tapTab("search", in: app)
        QA.shot("h1")
        QA.dumpTree(app, "h1")
        if QA.tap("search.history.clearAll", in: app, timeout: 5) { QA.shot("h2-cleared") }
        QA.dumpTree(app, "h2")
    }

    func pause(_ t: TimeInterval) { _ = XCTWaiter().wait(for: [XCTestExpectation()], timeout: t) }

    func testSuggestions() {
        let app = QA.launch(signOut: true)
        QA.tapTab("search", in: app)
        let field = QA.element("search.field", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        QA.type("taylor sw", into: field, in: app)
        pause(4)
        QA.shot("u1-suggestions")
        QA.dumpTree(app, "u1-suggestions")
        // history entry via typing prefix of recent
        field.press(forDuration: 1.0)
        QA.shot("u2-longpress")
    }

    func testSuggestions2() {
        let app = QA.launch(signOut: true)
        QA.tapTab("search", in: app)
        let field = QA.element("search.field", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        pause(1)
        app.typeText("mus")
        pause(3)
        QA.shot("v1")
        QA.log("focused=\(field.value(forKey: "hasKeyboardFocus") ?? "?")")
        app.typeText("ic")
        pause(3)
        QA.shot("v2")
    }

    func avatar(_ app: XCUIApplication, index: Int = 0) -> XCUIElement {
        let q = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.' AND label == ''"))
        let hits = q.allElementsBoundByIndex.filter { $0.frame.width < 40 && $0.frame.width > 30 && $0.isHittable }
        return hits.count > index ? hits[index] : q.firstMatch
    }

    func testChannel() {
        let app = QA.launch(signOut: true)
        _ = QA.firstVideoCard(in: app)
        let a = avatar(app)
        XCTAssertTrue(a.waitForExistence(timeout: 10))
        a.tap()
        _ = QA.element("channel.header", in: app).waitForExistence(timeout: 15)
        pause(2)
        QA.shot("c1-channel")
        QA.dumpTree(app, "c1-channel")
        QA.tap("channel.followButton", in: app)
        pause(1)
        QA.shot("c2-followed")
        QA.tap("channel.followButton", in: app)
        QA.shot("c3-subscribed-menu")
        QA.dumpTree(app, "c3-menu")
    }

    func openChannel(_ app: XCUIApplication) {
        _ = QA.firstVideoCard(in: app)
        let a = avatar(app)
        XCTAssertTrue(a.waitForExistence(timeout: 10))
        a.tap()
        _ = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Subscribe'")).firstMatch.waitForExistence(timeout: 15)
    }

    func testChannelSubscribe() {
        let app = QA.launch(signOut: true)
        openChannel(app)
        pause(3)
        if app.buttons["Subscribed"].exists { app.buttons["Subscribed"].tap(); app.buttons["Unsubscribe"].firstMatch.tap(); pause(1) }
        let sub = app.buttons["Subscribe"]
        sub.tap()
        pause(1.5)
        QA.shot("d1-after-subscribe")
        QA.dumpTree(app, "d1")
        let subd = app.buttons["Subscribed"]
        QA.log("Subscribed exists=\(subd.exists)")
        if subd.exists { subd.tap(); pause(1); QA.shot("d2-menu"); QA.dumpTree(app, "d2") }
        // back and check Subscriptions
        app.buttons["Unsubscribe"].firstMatch.tap()
        pause(1)
        QA.shot("d3-unsub")
        QA.log("Subscribe back=\(app.buttons["Subscribe"].exists)")
        app.buttons["Subscribe"].tap()
        pause(1)
        app.buttons["BackButton"].tap()
        pause(1)
        QA.shot("d4-back")
        QA.tapTab("subscriptions", in: app)
        pause(4)
        QA.shot("d5-subs")
        QA.tapTab("account", in: app)
        QA.tap("account.channels", in: app)
        pause(2)
        QA.shot("d6-channels")
    }

    func testChannelTabs() {
        let app = QA.launch(signOut: true)
        openChannel(app)
        // description
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'earf'")).firstMatch.tap()
        pause(1.5)
        QA.shot("e1-about")
        QA.dumpTree(app, "e1-about")
        if app.buttons["Done"].exists { app.buttons["Done"].tap() }
        pause(1)
        // More menu
        app.buttons["More"].firstMatch.tap()
        pause(1)
        QA.shot("e2-more")
        QA.dumpTree(app, "e2-more")
        app.tap()
        pause(1)
        // playlists tab
        app.buttons["Playlists"].firstMatch.tap()
        pause(3)
        QA.shot("e3-playlists")
        QA.dumpTree(app, "e3-playlists")
    }

    func testCardMenu() {
        let app = QA.launch(signOut: true)
        _ = QA.firstVideoCard(in: app)
        let more = app.buttons.matching(NSPredicate(format: "label == 'More actions'")).firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        more.tap()
        pause(1)
        QA.shot("m1-menu")
        QA.dumpTree(app, "m1-menu")
        // long press context menu
        app.tap()
        pause(1)
        let card = QA.firstVideoCard(in: app)!
        card.press(forDuration: 1.2)
        pause(1)
        QA.shot("m2-longpress")
    }

    func testScrollBehaviors() {
        let app = QA.launch(signOut: true)
        _ = QA.firstVideoCard(in: app)
        QA.shot("r0")
        let list = QA.element("featured.list", in: app)
        QA.log("list exists \(list.exists)")
        app.swipeUp(); app.swipeUp()
        pause(1)
        QA.shot("r1-scrolled")
        QA.dumpTree(app, "r1")
        app.swipeDown()
        pause(1)
        QA.shot("r2-down")
        // tab re-tap scroll to top
        QA.tapTab("featured", in: app)
        pause(1.5)
        QA.shot("r3-retap")
    }

    func testRetapAndRefresh() {
        let app = QA.launch(signOut: true)
        _ = QA.firstVideoCard(in: app)
        for _ in 0..<4 { app.swipeUp() }
        pause(1)
        QA.shot("w1-scrolled")
        QA.tapTab("featured", in: app)
        pause(1.5)
        QA.shot("w2-after-1st-tap")
        QA.tapTab("featured", in: app)
        pause(1.5)
        QA.shot("w3-after-2nd-tap")
        // pull to refresh
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        let bot = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        top.press(forDuration: 0.1, thenDragTo: bot)
        QA.shot("w4-pull-immediate")
        pause(1)
        QA.shot("w5-pull-1s")
        pause(4)
        QA.shot("w6-pull-done")
    }

    func testPagination() {
        let app = QA.launch(signOut: true)
        _ = QA.firstVideoCard(in: app)
        var counts: [Int] = []
        for i in 0..<14 {
            app.swipeUp(velocity: .fast)
            pause(0.7)
            let n = Set(cardIDs(app)).count
            counts.append(n)
            if i % 4 == 3 { QA.shot("p\(i)") }
        }
        QA.log("visible counts \(counts)")
        QA.shot("p-end")
    }

    func testPlaylist() {
        let app = QA.launch(signOut: true)
        QA.tapTab("account", in: app)
        QA.tap("account.channels", in: app)
        let nin = app.staticTexts["Nintendo of America"]
        XCTAssertTrue(nin.waitForExistence(timeout: 10))
        nin.tap()
        _ = app.buttons["Playlists"].waitForExistence(timeout: 15)
        pause(2)
        QA.shot("y1-nintendo")
        app.buttons["Playlists"].firstMatch.tap()
        pause(4)
        QA.shot("y2-playlists")
        QA.dumpTree(app, "y2")
        app.staticTexts["The Duskbloods | Nintendo Switch 2"].firstMatch.tap()
        pause(5)
        QA.shot("y3-playlist")
        QA.dumpTree(app, "y3")
    }

    func testPlaylistMore() {
        let app = QA.launch(signOut: true)
        QA.tapTab("account", in: app)
        QA.tap("account.channels", in: app)
        app.staticTexts["Nintendo of America"].tap()
        _ = app.buttons["Playlists"].waitForExistence(timeout: 15)
        app.buttons["Playlists"].firstMatch.tap()
        pause(4)
        app.staticTexts["The Duskbloods | Nintendo Switch 2"].firstMatch.tap()
        pause(5)
        let more = app.buttons.matching(NSPredicate(format: "label == 'More actions'")).firstMatch
        if more.exists { more.tap(); pause(1); QA.shot("z1-menu") ; app.tap(); pause(1) }
        // tap a row => watch
        QA.firstVideoCard(in: app)?.tap()
        pause(6)
        QA.shot("z2-watch")
    }

    func testSearchHistoryOps() {
        let app = QA.launch(signOut: true)
        QA.tapTab("search", in: app)
        QA.dumpTree(app, "k0")
        QA.shot("k0")
        // remove one entry
        let rm = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove '")).firstMatch
        QA.log("remove btn exists \(rm.exists) \(rm.label) frame \(rm.frame)")
        if rm.exists { rm.tap(); pause(1); QA.shot("k1-removed") }
        // tap a recent
        let rec = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'search.history.' AND identifier != 'search.history.clearAll'")).firstMatch
        QA.log("recent exists \(rec.exists) \(rec.identifier)")
        if rec.exists { rec.tap(); _ = QA.firstVideoCard(in: app); QA.shot("k2-recent-results") }
        // clear x
        app.buttons["Clear search"].tap()
        pause(1)
        QA.shot("k3-after-clear")
        app.buttons["search.history.clearAll"].firstMatch.tap()
        pause(1)
        QA.shot("k4-cleared")
        QA.dumpTree(app, "k4")
    }

    func testSearchFilterApply() {
        let app = QA.launch(signOut: true)
        QA.tapTab("search", in: app)
        let f = QA.element("search.field", in: app)
        QA.type("cats", into: f, in: app)
        app.keyboards.buttons["search"].tap()
        _ = QA.firstVideoCard(in: app)
        QA.tap("search.filterButton", in: app)
        pause(1)
        app.buttons["View count"].tap()
        app.buttons["Last hour"].tap()
        QA.shot("l1-filter-chosen")
        app.buttons["Apply"].tap()
        pause(4)
        QA.shot("l2-applied")
        QA.dumpTree(app, "l2")
        // result tap opens watch
        QA.firstVideoCard(in: app)?.tap()
        pause(4)
        QA.shot("l3-watch")
    }

    func testRapidAndRotate() {
        let app = QA.launch(signOut: true)
        for _ in 0..<3 { for t in ["popular","subscriptions","search","featured","account"] { QA.tapTab(t, in: app) } }
        QA.shot("q1-rapid")
        QA.tapTab("featured", in: app)
        _ = QA.firstVideoCard(in: app)
        XCUIDevice.shared.orientation = .landscapeLeft
        pause(2)
        QA.shot("q2-landscape-featured")
        QA.tapTab("search", in: app)
        pause(1)
        QA.shot("q3-landscape-search")
        XCUIDevice.shared.orientation = .portrait
        pause(1)
        XCUIDevice.shared.press(.home)
        pause(1)
        app.activate()
        pause(2)
        QA.shot("q4-after-background")
    }

    func testSearchRetap() {
        let app = QA.launch(signOut: true)
        QA.tapTab("search", in: app)
        QA.tap("search.browse.Gaming", in: app)
        _ = QA.firstVideoCard(in: app)
        QA.tapTab("featured", in: app)
        QA.tapTab("search", in: app)
        pause(1)
        QA.shot("n1-return-search")
        QA.tapTab("search", in: app)
        pause(1)
        QA.shot("n2-retap-search")
        // tap result opens watch
        QA.firstVideoCard(in: app)?.tap()
        pause(4)
        QA.shot("n3-watch")
    }

    func testUnfollowAll() {
        let app = QA.launch(signOut: true)
        for _ in 0..<5 {
            QA.tapTab("account", in: app)
            if !app.buttons["account.channels"].exists && !QA.element("account.channels", in: app).waitForExistence(timeout: 5) { break }
            QA.tap("account.channels", in: app)
            let cell = app.cells.firstMatch
            if !cell.waitForExistence(timeout: 5) { break }
            cell.tap()
            _ = app.buttons["Subscribed"].waitForExistence(timeout: 15)
            if app.buttons["Subscribed"].exists { app.buttons["Subscribed"].tap(); app.buttons["Unsubscribe"].firstMatch.tap(); pause(1) }
            app.buttons["BackButton"].tap()
            pause(1)
            app.buttons["BackButton"].firstMatch.tap()
        }
        QA.tapTab("subscriptions", in: app)
        pause(3)
        QA.shot("o1-subs-empty")
        QA.dumpTree(app, "o1")
        QA.tapTab("account", in: app)
        QA.tap("account.channels", in: app)
        pause(2)
        QA.shot("o2-channels-empty")
        QA.tap("feed.emptyState.searchButton", in: app)
        pause(1)
        QA.shot("o3-find-channels")
    }
}
