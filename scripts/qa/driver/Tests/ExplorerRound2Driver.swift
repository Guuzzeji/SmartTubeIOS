import XCTest

final class ExplorerRound2Driver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func moreButtons(_ app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label == 'More actions'"))
    }
    func id(of el: XCUIElement) -> String { el.identifier.replacingOccurrences(of: "video.card.", with: "") }

    /// Open the card menu of the first on-screen card, return its video id.
    func openMenu(_ app: XCUIApplication, index: Int = 0) -> String {
        let more = moreButtons(app).element(boundBy: index)
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        QA.wait(more, "hittable == true", timeout: 8)
        let vid = id(of: more)
        more.tap()
        return vid
    }
    func openMenu(_ app: XCUIApplication, vid: String) {
        let more = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == 'More actions'", "video.card.\(vid)")).firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        QA.wait(more, "hittable == true", timeout: 8)
        more.tap()
    }
    func tapMenu(_ app: XCUIApplication, _ label: String) -> Bool {
        let b = app.buttons[label].firstMatch
        guard b.waitForExistence(timeout: 5) else { QA.log("MENU MISSING \(label)"); return false }
        b.tap(); return true
    }
    func menuLabels(_ app: XCUIApplication) -> [String] {
        ["Favorite", "Unfavorite", "Save to Watch later", "Remove from Watch later", "Add to playlist", "Share", "Go to channel"]
            .filter { app.buttons[$0].firstMatch.exists }
    }
    func toastText(_ app: XCUIApplication) -> String {
        let t = app.staticTexts.matching(NSPredicate(format: "identifier == 'player.toast' OR label CONTAINS[c] 'saved' OR label CONTAINS[c] 'added' OR label CONTAINS[c] 'favorite' OR label CONTAINS[c] 'watch later'")).firstMatch
        return t.waitForExistence(timeout: 3) ? t.label : "<none>"
    }
    func openAccountRow(_ app: XCUIApplication, _ id: String) {
        QA.tapTab("account", in: app)
        _ = QA.tap(id, in: app)
    }

    func testMenu() {
        let app = QA.launch(["--uitesting-tab=featured"])
        guard QA.firstVideoCard(in: app) != nil else { QA.log("NO CARD"); return }
        // count channel-less cards
        let n = moreButtons(app).count
        var disabled = 0
        for i in 0..<n {
            let vid = id(of: moreButtons(app).element(boundBy: i))
            let av = app.buttons.matching(NSPredicate(format: "identifier == 'video.card.%@' AND label == ''", vid)).firstMatch
            if av.exists && !av.isEnabled { disabled += 1 }
        }
        QA.log("featured cards visible \(n), avatar disabled \(disabled)")

        // Favorite
        let vid = openMenu(app, index: 0)
        QA.log("card \(vid) menu: \(menuLabels(app))")
        _ = tapMenu(app, "Favorite")
        QA.shot("m2-after-fav")
        QA.log("toast: \(toastText(app))")
        // Reopen: should say Unfavorite
        _ = openMenu(app, index: 0)
        QA.log("menu after fav: \(menuLabels(app))")
        QA.shot("m3-menu-after-fav")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        openAccountRow(app, "account.favorites")
        QA.shot("m4-favorites")
        QA.dumpTree(app, "m4-favorites")
        let favCard = QA.element("video.card.\(vid)", in: app)
        QA.log("favorite listed: \(favCard.waitForExistence(timeout: 5))")
        // long press on favorites row
        favCard.press(forDuration: 1.0)
        QA.shot("m5-fav-longpress")
        QA.log("longpress menu in favorites: \(menuLabels(app))")
        if tapMenu(app, "Unfavorite") {
            QA.shot("m6-after-unfav")
            QA.log("fav still listed after unfavorite: \(QA.element("video.card.\(vid)", in: app).waitForExistence(timeout: 2))")
        }
    }

    func testMenuShareLater() {
        let app = QA.launch(["--uitesting-tab=featured"])
        guard QA.firstVideoCard(in: app) != nil else { QA.log("NO CARD"); return }
        // Share
        let vid = openMenu(app, index: 0)
        _ = tapMenu(app, "Share")
        QA.shot("s1-share")
        let sheet = app.otherElements["ActivityListView"].firstMatch
        QA.log("share sheet: \(sheet.waitForExistence(timeout: 5)) closeBtn \(app.buttons["Close"].exists)")
        QA.dumpTree(app, "s1-share")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        QA.log("share sheet dismissed by tap outside: \(!sheet.waitForExistence(timeout: 1) || QA.wait(sheet, "exists == false", timeout: 5))")
        QA.shot("s2-after-share")
        // Watch later
        QA.wait(app.buttons["More actions"].firstMatch, "hittable == true", timeout: 8)
        openMenu(app, vid: vid)
        QA.log("wl card \(vid) menu \(menuLabels(app))")
        _ = tapMenu(app, "Save to Watch later")
        let t0 = Date()
        QA.log("toast: \(toastText(app)) after \(Date().timeIntervalSince(t0))")
        QA.shot("s3-wl-toast")
        openMenu(app, vid: vid)
        QA.log("menu after WL save: \(menuLabels(app))")
        QA.shot("s4-menu-after-wl")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        openAccountRow(app, "account.watchLater")
        QA.shot("s5-watchlater")
        QA.dumpTree(app, "s5-watchlater")
        let c = QA.element("video.card.\(vid)", in: app)
        QA.log("wl listed: \(c.waitForExistence(timeout: 10))")
        c.press(forDuration: 1.0)
        QA.shot("s6-wl-longpress")
        QA.log("wl list menu: \(menuLabels(app))")
        if tapMenu(app, "Remove from Watch later") {
            QA.shot("s7-after-remove")
            QA.log("wl still listed: \(QA.element("video.card.\(vid)", in: app).waitForExistence(timeout: 3))")
        }
    }

    func testMenuPlaylist() {
        let app = QA.launch(["--uitesting-tab=featured"])
        guard QA.firstVideoCard(in: app) != nil else { QA.log("NO CARD"); return }
        let vid = openMenu(app, index: 3)
        _ = tapMenu(app, "Add to playlist")
        QA.shot("p1-picker")
        QA.dumpTree(app, "p1-picker")
        let rows = app.sheets.firstMatch.exists
        QA.log("picker sheet: \(rows) vid \(vid)")
        let btns = app.buttons.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty }
        QA.log("picker buttons: \(btns.prefix(12))")
        QA.log("picker title: \(app.navigationBars.allElementsBoundByIndex.map(\.identifier))")
        let row = app.buttons["xperiment"].firstMatch
        if row.exists { row.tap() }
        QA.shot("p2-immediate")
        QA.dumpTree(app, "p2-immediate")
        let t0 = Date()
        QA.log("toast: \(toastText(app)) after \(Date().timeIntervalSince(t0))")
        QA.shot("p2-after-pick")
        QA.log("picker still up: \(app.buttons["Cancel"].waitForExistence(timeout: 2))")
    }

    func testLongPress() {
        let app = QA.launch(["--uitesting-tab=featured"])
        guard let card = QA.firstVideoCard(in: app) else { QA.log("NO CARD"); return }
        card.press(forDuration: 1.2)
        QA.shot("lp1")
        QA.log("longpress menu: \(menuLabels(app)) watchPageOpen: \(QA.element("watch.page", in: app).exists)")
    }

    // MARK: pull to refresh
    func cardIDs(_ app: XCUIApplication) -> [String] {
        let q = app.buttons.matching(NSPredicate(format: "label == 'More actions'"))
        return q.allElementsBoundByIndex.prefix(6).map { $0.identifier }
    }
    func pull(_ app: XCUIApplication, _ name: String) {
        let before = cardIDs(app)
        let t0 = Date()
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        QA.log("\(name): DRAG BEGIN \(Date().timeIntervalSince1970)")
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: 300, thenHoldForDuration: 2.5)
        QA.log("\(name): DRAG END \(Date().timeIntervalSince1970)")
        QA.shot("\(name)-released")
        let spinner = app.activityIndicators.firstMatch.exists
        QA.log("\(name): spinner after release \(spinner), elapsed \(Date().timeIntervalSince(t0))")
        _ = XCTWaiter().wait(for: [XCTestExpectation()], timeout: 0.01)
        QA.wait(app.activityIndicators.firstMatch, "exists == false", timeout: 15)
        QA.shot("\(name)-settled")
        let after = cardIDs(app)
        QA.log("\(name): before \(before.prefix(3)) after \(after.prefix(3)) changed=\(before != after)")
    }

    func testPull() {
        let app = QA.launch(["--uitesting-tab=featured"])
        guard QA.firstVideoCard(in: app) != nil else { QA.log("NO CARD"); return }
        pull(app, "pf-featured")
        QA.tapTab("subscriptions", in: app)
        _ = QA.firstVideoCard(in: app)
        pull(app, "pf-subs")
        // channel via card menu Go to channel on subs
        let more = app.buttons.matching(NSPredicate(format: "label == 'More actions'")).firstMatch
        more.tap()
        if app.buttons["Go to channel"].waitForExistence(timeout: 3) {
            app.buttons["Go to channel"].tap()
            QA.log("channel view: \(QA.element("channel.view", in: app).waitForExistence(timeout: 10))")
            _ = QA.firstVideoCard(in: app)
            pull(app, "pf-channel")
        } else { QA.log("no Go to channel on subs card") ; QA.shot("pf-nochan")}
    }

    func testPullPlaylist() {
        let app = QA.launch(["--uitesting-tab=account"])
        QA.tap("account.playlists", in: app)
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.'")).element(boundBy: 2)
        _ = row.waitForExistence(timeout: 15)
        QA.shot("pp-list")
        row.tap()
        _ = QA.firstVideoCard(in: app)
        QA.shot("pp-open")
        pull(app, "pf-playlist")
    }

    // MARK: search
    func search(_ app: XCUIApplication, _ q: String) {
        QA.tapTab("search", in: app)
        let f = QA.element("search.field", in: app)
        XCTAssertTrue(f.waitForExistence(timeout: 10))
        QA.type(q + "\n", into: f, in: app)
    }
    func testSearchFilters() {
        let app = QA.launch(["--uitesting-tab=search"])
        search(app, "swift tutorial")
        let t0 = Date()
        _ = QA.firstVideoCard(in: app)
        QA.log("search results after \(Date().timeIntervalSince(t0))")
        QA.shot("sf0-results")
        QA.dumpTree(app, "sf0-results")
        QA.tap("search.filterButton", in: app)
        QA.shot("sf1-sheet"); QA.dumpTree(app, "sf1-sheet")
        let sh = app.descendants(matching: .any)["search.filterSheet"].firstMatch
        QA.log("sheet exists \(sh.exists)")
        let all = app.buttons.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty }
        QA.log("sheet buttons: \(all)")
    }

    func openFilterLarge(_ app: XCUIApplication) {
        QA.tap("search.filterButton", in: app)
        let g = app.buttons["Sheet Grabber"].firstMatch
        if g.waitForExistence(timeout: 5) { g.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05))) }
    }
    func filterLabels(_ app: XCUIApplication) -> [String] {
        app.buttons.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty && !$0.contains(",") && !$0.contains("More actions") }
    }
    func testFilterLarge() {
        let app = QA.launch(["--uitesting-tab=search"])
        search(app, "swift tutorial")
        _ = QA.firstVideoCard(in: app)
        openFilterLarge(app)
        QA.shot("sf2-large"); QA.dumpTree(app, "sf2-large")
        QA.log("labels: \(filterLabels(app))")
    }

    func pick(_ app: XCUIApplication, _ label: String) -> Bool {
        let b = app.buttons[label].firstMatch
        for _ in 0..<4 {
            if b.exists && b.isHittable { b.tap(); return true }
            app.swipeUp()
        }
        QA.log("filter option not reachable: \(label)")
        return false
    }
    func applyFilter(_ app: XCUIApplication, _ labels: [String], shot: String) {
        openFilterLarge(app)
        for l in labels { _ = pick(app, l) }
        QA.shot("\(shot)-sheet")
        QA.log("\(shot) labels seen: \(filterLabels(app))")
        let ap = app.buttons["Apply"].firstMatch
        if !ap.isHittable { app.swipeDown() }
        ap.tap()
        _ = app.buttons["Apply"].waitForNonExistence(timeout: 5)
        let t0 = Date()
        _ = QA.firstVideoCard(in: app, timeout: 12)
        QA.log("\(shot) first content \(Date().timeIntervalSince(t0))")
        QA.shot("\(shot)-results"); QA.dumpTree(app, "\(shot)-results")
    }
    func testFilterDate() {
        let app = QA.launch(["--uitesting-tab=search"])
        search(app, "swift tutorial"); _ = QA.firstVideoCard(in: app)
        applyFilter(app, ["This week"], shot: "fd-week")
        applyFilter(app, ["This week", "Today"], shot: "fd-today")
        applyFilter(app, ["Upload date", "Anytime"], shot: "fd-sortdate")
    }
    func testFilterType() {
        let app = QA.launch(["--uitesting-tab=search"])
        search(app, "swift tutorial"); _ = QA.firstVideoCard(in: app)
        applyFilter(app, ["Channel"], shot: "ft-channel")
        applyFilter(app, ["Playlist"], shot: "ft-playlist")
        applyFilter(app, ["Video"], shot: "ft-video")
    }
    func testFilterDur() {
        let app = QA.launch(["--uitesting-tab=search"])
        search(app, "swift tutorial"); _ = QA.firstVideoCard(in: app)
        applyFilter(app, ["Under 4 minutes"], shot: "fu-short")
        applyFilter(app, ["Over 20 minutes"], shot: "fu-long")
    }

    func testChannelType() {
        let app = QA.launch(["--uitesting-tab=search"])
        search(app, "fireship"); _ = QA.firstVideoCard(in: app)
        applyFilter(app, ["Channel"], shot: "fc-channel")
        QA.log("channel-type results tree buttons: \(filterLabels(app).prefix(12))")
    }

    func testFilterMatrix() {
        let cases: [(String, [String])] = [
            ("fm-playlist", ["Playlist"]), ("fm-short", ["Under 4 minutes"]), ("fm-long", ["Over 20 minutes"]),
            ("fm-mid", ["4 – 20 minutes"]), ("fm-views", ["View count"]), ("fm-rating", ["Rating"]),
            ("fm-month", ["This month"]), ("fm-year", ["This year"]), ("fm-movie", ["Movie"]),
        ]
        for (name, labels) in cases {
            let app = QA.launch(["--uitesting-tab=search"])
            search(app, "swift tutorial"); _ = QA.firstVideoCard(in: app)
            applyFilter(app, labels, shot: name)
            let cnt = app.buttons.matching(NSPredicate(format: "label == 'More actions'")).count
            let empty = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'No Results'")).firstMatch.exists
            QA.log("\(name): video rows \(cnt) empty=\(empty)")
        }
    }

    func testFilterResetCancel() {
        let app = QA.launch(["--uitesting-tab=search"])
        search(app, "swift tutorial"); _ = QA.firstVideoCard(in: app)
        applyFilter(app, ["This month", "Under 4 minutes"], shot: "fr-two")
        let chips = app.buttons.matching(NSPredicate(format: "label == 'Remove filter'")).count
        QA.log("chips after 2 facets: \(chips)")
        // reopen, Reset, then Cancel: chips must remain
        openFilterLarge(app)
        let reset = app.buttons["Reset"].firstMatch
        for _ in 0..<4 where !(reset.exists && reset.isHittable) { app.swipeUp() }
        QA.shot("fr-sheet-prefilled")
        QA.log("reset enabled \(reset.isEnabled) hittable \(reset.isHittable)")
        reset.tap()
        QA.shot("fr-after-reset")
        app.buttons["Cancel"].firstMatch.tap()
        _ = app.buttons["Cancel"].waitForNonExistence(timeout: 5)
        QA.shot("fr-after-cancel")
        QA.log("chips after reset+cancel (expect 2): \(app.buttons.matching(NSPredicate(format: "label == 'Remove filter'")).count)")
        // reopen, Reset, Apply: chips gone
        openFilterLarge(app)
        for _ in 0..<4 where !(reset.exists && reset.isHittable) { app.swipeUp() }
        reset.tap()
        for _ in 0..<4 where !app.buttons["Apply"].isHittable { app.swipeDown() }
        app.buttons["Apply"].firstMatch.tap()
        _ = QA.firstVideoCard(in: app, timeout: 10)
        QA.shot("fr-after-reset-apply")
        QA.log("chips after reset+apply (expect 0): \(app.buttons.matching(NSPredicate(format: "label == 'Remove filter'")).count)")
        // remove single chip
    }

    func testChannelRecon() {
        let app = QA.launch(["--uitesting-deeplink-channel=UCsBjURrPoezykLs9EqgamOA"])
        let v = QA.element("channel.view", in: app)
        QA.log("channel loaded \(QA.secondsUntilExists(v))")
        _ = QA.firstVideoCard(in: app)
        QA.shot("c0"); QA.dumpTree(app, "c0")
    }

    func testChannelFlow() {
        let app = QA.launch(["--uitesting-deeplink-channel=UCsBjURrPoezykLs9EqgamOA"])
        _ = QA.element("channel.view", in: app).waitForExistence(timeout: 10)
        _ = QA.firstVideoCard(in: app)
        // description sheet
        let desc = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'High-intensity'")).firstMatch
        desc.tap()
        QA.shot("cf1-desc"); QA.dumpTree(app, "cf1-desc")
        QA.log("desc sheet Done: \(app.buttons["Done"].waitForExistence(timeout: 4))")
        if app.buttons["Done"].exists { app.buttons["Done"].tap() }
        _ = app.buttons["Done"].waitForNonExistence(timeout: 4)
        // more menu
        app.buttons.matching(NSPredicate(format: "label == 'More' AND identifier == 'channel.header'")).firstMatch.tap()
        QA.shot("cf2-more")
        QA.log("more items: \(app.buttons.allElementsBoundByIndex.map(\.label).filter { $0.contains("SponsorBlock") || $0 == "Share" })")
        if app.buttons["Share"].exists { app.buttons["Share"].tap(); QA.shot("cf3-share"); QA.log("share sheet \(app.otherElements["ActivityListView"].waitForExistence(timeout: 5))"); app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap() }
        else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap() }
        // pagination
        var seen = Set<String>()
        for page in 0..<6 {
            for b in app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.'")).allElementsBoundByIndex { seen.insert(b.identifier) }
            QA.log("page \(page): unique cards \(seen.count)")
            if page == 1 { QA.shot("cf4-scrolled") }
            app.swipeUp(velocity: .fast)
        }
        QA.shot("cf5-after-5-pages")
        QA.dumpTree(app, "cf5-after-5-pages")
        let picker = app.descendants(matching: .any)["channel.tabPicker"].firstMatch
        QA.log("picker hittable after scroll: \(picker.exists && picker.isHittable); floating buttons: \(app.buttons.allElementsBoundByIndex.map(\.label).filter { $0 == "Videos" || $0 == "Playlists" })")
    }

    func testChannelSub() {
        let app = QA.launch(["--uitesting-deeplink-channel=UCsBjURrPoezykLs9EqgamOA"])
        _ = QA.element("channel.view", in: app).waitForExistence(timeout: 10)
        _ = QA.firstVideoCard(in: app)
        for _ in 0..<3 { app.swipeUp(velocity: .fast) }
        let fp = app.buttons.matching(NSPredicate(format: "identifier == 'channel.floatingTabs' AND label == 'Playlists'")).firstMatch
        QA.log("floating playlists exists \(fp.waitForExistence(timeout: 5)) hittable \(fp.isHittable)")
        fp.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        QA.shot("cs1-playlists-floating")
        let pl = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'video' AND label CONTAINS ','")).firstMatch
        QA.dumpTree(app, "cs1-playlists")
        let fv = app.buttons["Videos"].firstMatch
        QA.log("seg videos hittable \(fv.waitForExistence(timeout: 3) && fv.isHittable)")
        fv.tap()
        QA.shot("cs2-videos-floating")
        // scroll to top
        for _ in 0..<6 { app.swipeDown(velocity: .fast) }
        let sub = app.buttons.matching(NSPredicate(format: "identifier == 'channel.header' AND (label == 'Subscribed' OR label == 'Subscribe')")).firstMatch
        QA.log("sub label before: \(sub.label)")
        sub.tap()
        QA.shot("cs3-after-tap")
        QA.dumpTree(app, "cs3-after-tap")
        QA.log("after first tap label: \(sub.label) alert: \(app.alerts.firstMatch.exists)")
        QA.log("buttons: \(app.buttons.allElementsBoundByIndex.map(\.label).filter { $0.contains("ubscri") })")
    }

    func testChannelUnsub() {
        let app = QA.launch(["--uitesting-deeplink-channel=UCsBjURrPoezykLs9EqgamOA"])
        _ = QA.element("channel.view", in: app).waitForExistence(timeout: 10)
        _ = QA.firstVideoCard(in: app)
        let sub = app.buttons.matching(NSPredicate(format: "identifier == 'channel.header' AND (label == 'Subscribed' OR label == 'Subscribe')")).firstMatch
        QA.log("before: \(sub.label)")
        sub.tap()
        QA.shot("cu1-menu")
        app.buttons["Unsubscribe"].firstMatch.tap()
        let t0 = Date()
        QA.log("after unsubscribe: wait Subscribe \(QA.wait(sub, "label == 'Subscribe'", timeout: 8)) in \(Date().timeIntervalSince(t0))")
        QA.shot("cu2-unsubscribed")
        sub.tap()
        let t1 = Date()
        QA.log("after resubscribe: wait Subscribed \(QA.wait(sub, "label == 'Subscribed'", timeout: 8)) in \(Date().timeIntervalSince(t1)) alert \(app.alerts.firstMatch.exists)")
        QA.shot("cu3-resubscribed")
        // relaunch and verify persisted
        let app2 = QA.launch(["--uitesting-deeplink-channel=UCsBjURrPoezykLs9EqgamOA"])
        let sub2 = app2.buttons.matching(NSPredicate(format: "identifier == 'channel.header' AND (label == 'Subscribed' OR label == 'Subscribe')")).firstMatch
        _ = sub2.waitForExistence(timeout: 10)
        QA.wait(sub2, "label == 'Subscribed'", timeout: 5)
        QA.log("after relaunch: \(sub2.label)")
    }

    func chip(_ el: XCUIElement, _ n: String) {
        QA.log("\(n): label='\(el.exists ? el.label : "-")' value='\((el.exists ? el.value as? String : nil) ?? "")' sel=\(el.exists && el.isSelected)")
    }
    func testLikeDislike() {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"])
        XCTAssertTrue(QA.element("watch.page", in: app).waitForExistence(timeout: 20))
        _ = QA.element("watch.subscribeButton", in: app).waitForExistence(timeout: 15)
        let like = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Like'")).firstMatch
        let dis = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Dislike'")).firstMatch
        _ = like.waitForExistence(timeout: 10)
        QA.shot("ld0"); chip(like, "like0"); chip(dis, "dis0")
        _ = QA.wait(like, "isEnabled == true", timeout: 10); chip(like, "like-enabled")
        let ex0 = XCTestExpectation(); _ = XCTWaiter().wait(for: [ex0], timeout: 3)
        like.tap(); QA.shot("ld1-liked"); chip(like, "like1"); chip(dis, "dis1")
        let ex = XCTestExpectation(); _ = XCTWaiter().wait(for: [ex], timeout: 2)
        QA.shot("ld1b-liked-2s")
        dis.tap(); QA.shot("ld2-disliked"); chip(like, "like2"); chip(dis, "dis2")
        dis.tap(); QA.shot("ld3-neither"); chip(like, "like3"); chip(dis, "dis3")
        QA.dumpTree(app, "ld3")
    }

    func testChapters() {
        let app = QA.launch(["--uitesting-tab=search"])
        search(app, "freeCodeCamp python full course for beginners")
        guard let c = QA.firstVideoCard(in: app) else { return }
        QA.log("opening \(c.identifier)")
        c.tap()
        XCTAssertTrue(QA.element("watch.page", in: app).waitForExistence(timeout: 20))
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 20)
        QA.shot("ch0"); QA.dumpTree(app, "ch0")
        let ch = QA.element("watch.chapters", in: app)
        QA.log("chapters row: \(ch.exists)")
        QA.tap("watch.description", in: app)
        QA.shot("ch1-desc"); QA.dumpTree(app, "ch1-desc")
        QA.log("desc links/buttons: \(app.buttons.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty }.prefix(30))")
        QA.log("desc links: \(app.links.allElementsBoundByIndex.map(\.label).prefix(10))")
        let ch2 = QA.element("watch.chapters", in: app)
        QA.log("chapters after desc: \(ch2.exists)")
        let link = app.links.firstMatch
        if link.exists { link.tap(); let sf = QA.safari(); QA.log("link opened safari/foreground: \(sf.wait(for: .runningForeground, timeout: 10))"); QA.shot("ch2-link"); }
    }

    func testChapterTapComments() {
        let app = QA.launch(["--uitesting-deeplink-video=eWRfhZUzrAc"])
        XCTAssertTrue(QA.element("watch.page", in: app).waitForExistence(timeout: 20))
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 20)
        let time = QA.element("player.currentTimeLabel", in: app)
        QA.log("time before: \(time.exists ? time.label : "-")")
        QA.tap("watch.description", in: app)
        let chap = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '3:11'")).firstMatch
        QA.log("chapter chip exists \(chap.waitForExistence(timeout: 8))")
        QA.shot("cc0-desc")
        chap.tap()
        QA.shot("cc1-after-chapter")
        QA.log("sheet still open after chapter tap: \(app.buttons["Done"].exists)")
        if app.buttons["Done"].exists { app.buttons["Done"].tap() }
        let play = QA.element("player.playPauseButton", in: app)
        if !play.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap() }
        _ = play.waitForExistence(timeout: 5)
        QA.log("time after chapter tap: \(time.exists ? time.label : "-")")
        QA.shot("cc1b-time")
        // comments
        QA.tap("watch.commentsRow", in: app)
        _ = QA.element("watch.commentsSheet", in: app).waitForExistence(timeout: 10)
        let first = app.buttons.matching(NSPredicate(format: "label CONTAINS 'repl'")).firstMatch
        _ = first.waitForExistence(timeout: 15)
        QA.shot("cc2-comments"); QA.dumpTree(app, "cc2-comments")
        var n = 0
        for i in 0..<5 {
            app.swipeUp(velocity: .fast)
            let c = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'comment'")).count
            QA.log("comments scroll \(i): comment elements \(c) texts \(app.staticTexts.count)")
            n = c
        }
        QA.shot("cc3-comments-scrolled")
        for _ in 0..<5 { app.swipeDown(velocity: .fast) }
        if first.exists { first.tap(); QA.shot("cc4-replies"); QA.dumpTree(app, "cc4-replies") }
    }

    func testSettingsRecon() {
        let app = QA.launch(["--uitesting-tab=account"])
        QA.tap("account.settingsButton", in: app)
        _ = app.navigationBars["Settings"].waitForExistence(timeout: 10)
        var seen = [String]()
        for i in 0..<8 {
            QA.shot("st-\(i)")
            let rows = app.cells.allElementsBoundByIndex.map { "\($0.label)|\($0.identifier)" }
            for r in rows where !seen.contains(r) { seen.append(r) }
            app.swipeUp()
        }
        QA.log("settings rows: \(seen)")
        QA.dumpTree(app, "st-tree")
    }

    func settingsInventory(_ app: XCUIApplication) -> (switches: [String: String], buttons: [String]) {
        var sw = [String: String](); var bt = [String]()
        for i in 0..<7 {
            for e in app.switches.allElementsBoundByIndex where !e.label.isEmpty { sw[e.label] = "\(e.value ?? "")" }
            for e in app.buttons.allElementsBoundByIndex where !e.label.isEmpty && !bt.contains(e.label) && e.frame.minY > 100 && e.frame.maxY < 790 { bt.append(e.label) }
            if i < 6 { app.swipeUp() }
        }
        return (sw, bt)
    }
    func testSettingsInventory() {
        let app = QA.launch(["--uitesting-tab=account"])
        QA.tap("account.settingsButton", in: app)
        _ = app.navigationBars["Settings"].waitForExistence(timeout: 10)
        QA.shot("si-0")
        let inv = settingsInventory(app)
        QA.log("SWITCHES: \(inv.switches.sorted { $0.key < $1.key })")
        QA.log("BUTTONS: \(inv.buttons)")
    }

    func openSettings(_ app: XCUIApplication) {
        QA.tapTab("account", in: app)
        QA.tap("account.settingsButton", in: app)
        _ = app.navigationBars["Settings"].waitForExistence(timeout: 10)
    }
    func scrollTo(_ el: XCUIElement, _ app: XCUIApplication) {
        for _ in 0..<8 where !(el.exists && el.isHittable) { app.swipeUp() }
        for _ in 0..<8 where !(el.exists && el.isHittable) { app.swipeDown() }
    }
    let toggles = ["Autoplay next video", "Background play", "Picture in Picture", "Save watch history", "DeArrow", "SponsorBlock", "Share crash reports"]
    func testTogglesFlip() {
        let app = QA.launch(["--uitesting-tab=account"])
        openSettings(app)
        for t in toggles {
            let sw = app.switches[t].firstMatch
            scrollTo(sw, app)
            let before = "\(sw.value ?? "")"
            sw.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            let ex = XCTestExpectation(); _ = XCTWaiter().wait(for: [ex], timeout: 0.6)
            QA.log("toggle \(t): \(before) -> \(sw.value ?? "")")
        }
    }
    func testTogglesAfterRelaunch() {
        let app = QA.launch(["--uitesting-tab=account"])
        openSettings(app)
        for t in toggles {
            let sw = app.switches[t].firstMatch
            scrollTo(sw, app)
            QA.log("after relaunch \(t) = \(sw.value ?? "")")
        }
    }
    func testSponsorToggle() {
        let app = QA.launch(["--uitesting-tab=account"])
        openSettings(app)
        let sw = app.switches["SponsorBlock"].firstMatch
        scrollTo(sw, app)
        QA.shot("sb0")
        QA.log("sb frame \(sw.frame) value \(sw.value ?? "")")
        sw.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let ex = XCTestExpectation(); _ = XCTWaiter().wait(for: [ex], timeout: 1)
        QA.shot("sb1")
        QA.log("sb after tap \(sw.value ?? "")")
    }
    func testTogglesRestore() {
        let app = QA.launch(["--uitesting-tab=account"])
        openSettings(app)
        for t in toggles where t != "SponsorBlock" {
            let sw = app.switches[t].firstMatch
            scrollTo(sw, app)
            sw.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            let ex = XCTestExpectation(); _ = XCTWaiter().wait(for: [ex], timeout: 0.6)
            QA.log("restore \(t) = \(sw.value ?? "")")
        }
    }

    func visit(_ app: XCUIApplication, prefix: String, shot: String, back: Bool = true) {
        let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        scrollTo(b, app)
        if !b.exists { QA.log("MISSING row \(prefix)"); return }
        b.tap()
        let ex = XCTestExpectation(); _ = XCTWaiter().wait(for: [ex], timeout: 1.0)
        QA.shot(shot); QA.dumpTree(app, shot)
        QA.log("\(shot): nav bars \(app.navigationBars.allElementsBoundByIndex.map(\.identifier)) buttons \(app.buttons.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty && $0.count < 40 }.prefix(25))")
    }
    func testSettingsPages() {
        let app = QA.launch(["--uitesting-tab=account"])
        openSettings(app)
        QA.shot("sp-top")
        visit(app, prefix: "Quality on Wi-Fi", shot: "sp-wifi")
        // pick 1080p? choose second option if sheet/menu
        let opts = app.buttons.allElementsBoundByIndex.map(\.label)
        QA.log("wifi opts: \(opts.filter { $0.contains("p") && $0.count < 8 || $0 == "Auto" })")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.6)).tap()
        visit(app, prefix: "Quality on cellular", shot: "sp-cell")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.6)).tap()
        visit(app, prefix: "Wait before next", shot: "sp-wait")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.6)).tap()
        visit(app, prefix: "Accounts", shot: "sp-accounts")
        if app.buttons["BackButton"].exists { app.buttons["BackButton"].tap() }
        visit(app, prefix: "Excluded channels", shot: "sp-excluded")
        if app.buttons["BackButton"].exists { app.buttons["BackButton"].tap() }
        visit(app, prefix: "Playback diagnostics", shot: "sp-diag")
    }

    func testDiagAndClear() {
        let app = QA.launch(["--uitesting-tab=account"])
        openSettings(app)
        visit(app, prefix: "Playback diagnostics", shot: "dc-diag")
        let ver0 = "n/a"
        app.buttons["Refresh client config"].tap()
        QA.shot("dc-refresh-immediate")
        let ex = XCTestExpectation(); _ = XCTWaiter().wait(for: [ex], timeout: 4)
        QA.shot("dc-refresh-after")
        QA.log("version before \(ver0) after n/a; alerts \(app.alerts.count)")
        app.buttons["Settings"].firstMatch.tap()
        // clear history
        let clr = app.buttons["Clear watch history"].firstMatch
        scrollTo(clr, app)
        clr.tap()
        QA.shot("dc-clear-confirm")
        QA.log("clear confirm: alerts \(app.alerts.count) sheets \(app.sheets.count) buttons \(app.buttons.allElementsBoundByIndex.map(\.label).filter { $0.contains("Clear") || $0 == "Cancel" })")
        let confirm = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Clear' AND label != 'Clear watch history'")).firstMatch
        if confirm.exists { confirm.tap() } else if app.buttons["Cancel"].exists { app.buttons["Cancel"].tap() }
        QA.shot("dc-after-clear")
        app.buttons["Account"].firstMatch.tap()
        QA.tap("account.history", in: app)
        QA.shot("dc-history-after-clear")
        QA.log("history cards after clear: \(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.'")).count) empty=\(QA.element("feed.emptyState", in: app).waitForExistence(timeout: 5))")
    }

    func back(_ app: XCUIApplication) { let b = app.buttons["BackButton"].firstMatch; if b.waitForExistence(timeout: 3) { b.tap() } }
    func testAccountTour() {
        let app = QA.launch(["--uitesting-tab=account"])
        QA.tap("account.header", in: app)
        _ = app.buttons["Done"].waitForExistence(timeout: 5)
        QA.shot("at1-switcher"); QA.dumpTree(app, "at1-switcher")
        let own = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Spooder Man'")).firstMatch
        own.tap()
        let ex = XCTestExpectation(); _ = XCTWaiter().wait(for: [ex], timeout: 2)
        QA.shot("at2-after-own")
        QA.log("after tapping own account: Done exists \(app.buttons["Done"].exists) featured selected \(app.tabBars.buttons["Featured"].isSelected)")
        if app.buttons["Done"].exists { app.buttons["Done"].tap() }
        QA.tapTab("account", in: app)
        // History
        QA.tap("account.history", in: app)
        let c = QA.firstVideoCard(in: app)
        QA.log("history first card \(c?.identifier ?? "none")")
        c?.tap()
        QA.log("history item opens watch: \(QA.element("watch.page", in: app).waitForExistence(timeout: 10))")
        QA.shot("at3-history-watch")
        // minimize
        let bk = QA.element("player.backButton", in: app)
        if !bk.waitForExistence(timeout: 3) { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap() }
        if bk.waitForExistence(timeout: 5) { bk.tap() }
        QA.shot("at4-minimized")
        back(app)
        // Channels
        QA.tap("account.channels", in: app)
        let cell = app.cells.firstMatch
        _ = cell.waitForExistence(timeout: 15)
        QA.shot("at5-channels")
        cell.tap()
        QA.log("channel from list: \(QA.element("channel.view", in: app).waitForExistence(timeout: 10))")
        QA.shot("at6-channel")
        back(app); back(app)
        // Playlists
        QA.tap("account.playlists", in: app)
        _ = QA.firstVideoCard(in: app)
        QA.shot("at7-playlists"); QA.dumpTree(app, "at7-playlists")
        back(app)
        QA.tap("account.liked", in: app)
        _ = QA.firstVideoCard(in: app)
        QA.shot("at8-liked")
    }

    func settle(_ t: TimeInterval = 1.5) { let e = XCTestExpectation(); _ = XCTWaiter().wait(for: [e], timeout: t) }
    func minimize(_ app: XCUIApplication) {
        let bk = QA.element("player.backButton", in: app)
        if !bk.waitForExistence(timeout: 2) { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap() }
        if bk.waitForExistence(timeout: 5) { bk.tap() }
    }
    func testStress() {
        let app = QA.launch(["--uitesting-tab=featured"])
        guard let card = QA.firstVideoCard(in: app) else { return }
        // rapid double tap
        card.doubleTap()
        let w = QA.element("watch.page", in: app)
        QA.log("double-tap: watch page \(w.waitForExistence(timeout: 10)); error banner \(QA.element("player.errorBanner", in: app).exists)")
        settle(3); QA.shot("st1-doubletap")
        XCUIDevice.shared.orientation = .landscapeLeft; settle(2); QA.shot("st2-landscape")
        XCUIDevice.shared.orientation = .portrait; settle(2); QA.shot("st3-portrait")
        minimize(app); settle(1.5); QA.shot("st4-minimized")
        QA.log("mini bar: \(QA.element("miniPlayer.bar", in: app).exists)")
        QA.tapTab("search", in: app)
        search(app, "swift tutorial")
        if let c = QA.firstVideoCard(in: app) { c.tap() }
        QA.log("second video watch page: \(w.waitForExistence(timeout: 10))")
        settle(4); QA.shot("st5-second")
        QA.log("error banner after switching: \(QA.element("player.errorBanner", in: app).exists)")
        XCUIDevice.shared.press(.home); settle(2)
        app.activate(); settle(2); QA.shot("st6-fg")
        XCUIDevice.shared.orientation = .landscapeRight; settle(2); QA.shot("st7-landscape2")
        XCUIDevice.shared.orientation = .portrait; settle(2); QA.shot("st8-portrait2")
        QA.dumpTree(app, "st8")
    }
    func testTapWhileLoading() {
        let app = QA.launch(["--uitesting-tab=featured"])
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.' AND (label CONTAINS 'minute' OR label CONTAINS 'second')"))
        _ = QA.firstVideoCard(in: app)
        let a = cards.element(boundBy: 0); let idA = a.identifier
        a.tap()
        // immediately minimize and tap another card (before load settles)
        minimize(app)
        let b = cards.element(boundBy: 1); let idB = b.identifier
        b.tap()
        settle(5)
        QA.shot("tw1")
        QA.log("tap-while-loading A=\(idA) B=\(idB) watch.title='\(QA.element("watch.title", in: app).exists ? QA.element("watch.title", in: app).label : "-")' error=\(QA.element("player.errorBanner", in: app).exists)")
        QA.dumpTree(app, "tw1")
    }

    func testLandscapeReview() {
        let app = QA.launch(["--uitesting-tab=featured"])
        _ = QA.firstVideoCard(in: app)
        XCUIDevice.shared.orientation = .landscapeLeft; settle(2)
        QA.shot("ls1-feed"); QA.dumpTree(app, "ls1-feed")
        QA.tapTab("account", in: app); settle(1); QA.shot("ls2-account")
        QA.tap("account.settingsButton", in: app); settle(1.5); QA.shot("ls3-settings")
        app.swipeUp(); settle(1); QA.shot("ls3b-settings2")
        XCUIDevice.shared.orientation = .portrait; settle(1)
        QA.tapTab("search", in: app); settle(1)
        XCUIDevice.shared.orientation = .landscapeLeft; settle(1.5); QA.shot("ls4-search")
        XCUIDevice.shared.orientation = .portrait; settle(1)
        QA.tapTab("featured", in: app)
        XCUIDevice.shared.orientation = .landscapeLeft; settle(1.5)
        if let c = QA.firstVideoCard(in: app) { c.tap() }
        _ = QA.element("watch.page", in: app).waitForExistence(timeout: 10); settle(4)
        QA.shot("ls5-watch"); QA.dumpTree(app, "ls5-watch")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); settle(1); QA.shot("ls6-controls")
        XCUIDevice.shared.orientation = .portrait
    }

    func testLandscapeWatch() {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"])
        _ = QA.element("watch.page", in: app).waitForExistence(timeout: 15); settle(4)
        XCUIDevice.shared.orientation = .landscapeLeft; settle(3)
        QA.shot("lw1-watch"); QA.dumpTree(app, "lw1-watch")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); settle(1); QA.shot("lw2-controls")
        XCUIDevice.shared.orientation = .portrait; settle(2)
        minimize(app)
        XCUIDevice.shared.orientation = .landscapeLeft; settle(2); QA.shot("lw3-mini-landscape")
        XCUIDevice.shared.orientation = .portrait
    }
    func testLandscapeSearch() {
        let app = QA.launch(["--uitesting-tab=search"])
        XCUIDevice.shared.orientation = .landscapeLeft; settle(2); QA.shot("lsr1-browse")
        let f = QA.element("search.field", in: app)
        QA.type("swift\n", into: f, in: app); settle(1)
        QA.shot("lsr2-keyboard")
        _ = QA.firstVideoCard(in: app); settle(2); QA.shot("lsr3-results")
        XCUIDevice.shared.orientation = .portrait
    }

    func showControls(_ app: XCUIApplication) {
        let play = QA.element("player.playPauseButton", in: app)
        if !play.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap() }
        _ = play.waitForExistence(timeout: 5)
    }
    func testAudioTracks() {
        XCUIDevice.shared.orientation = .portrait
        let app = QA.launch(["--uitesting-tab=search"])
        search(app, "MrBeast")
        guard let c = QA.firstVideoCard(in: app) else { return }
        QA.log("opening \(c.identifier)")
        c.tap()
        _ = QA.element("watch.page", in: app).waitForExistence(timeout: 15); settle(4)
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 25)
        QA.shot("au0"); QA.dumpTree(app, "au0")
        for _ in 0..<2 { app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.495)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.495))) }
        let mb = QA.element("player.moreButton", in: app)
        QA.log("more button hittable \(mb.isHittable)")
        mb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        QA.shot("au1-more")
        QA.log("more rows: \(app.buttons.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty && $0.count < 50 }.prefix(20))")
        let at = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Audio track'")).firstMatch
        QA.log("audio track row exists \(at.exists)")
        if at.exists {
            at.tap(); QA.shot("au2-tracks")
            let sp = app.buttons["Spanish"].firstMatch
            if sp.exists { sp.tap(); settle(3); QA.shot("au3-spanish")
                for _ in 0..<2 { app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.495)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.495))) }
                QA.element("player.moreButton", in: app).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                QA.log("row after pick: \(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Audio track'")).firstMatch.label)") }
            QA.log("track options: \(app.buttons.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty && $0.count < 40 }.prefix(25))")
        }
    }
    func testCaptionsToggle() {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"])
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 25)
        QA.element("watch.commentsRow", in: app).swipeLeft()
        let cap = QA.element("player.captionsMenu", in: app)
        QA.log("captions chip exists \(cap.waitForExistence(timeout: 5)) label '\(cap.label)'")
        cap.tap(); QA.shot("cp1-menu")
        let opts = app.buttons.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty && $0.count < 50 }
        QA.log("caption options: \(opts.prefix(16))")
        let en = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'English'")).firstMatch
        if en.exists { en.tap() } else { QA.log("no English track") }
        settle(2)
        QA.shot("cp2-on")
        QA.log("chip after on: '\(cap.label)' value '\(cap.value ?? "")'")
        let sub = app.staticTexts.matching(NSPredicate(format: "identifier CONTAINS 'caption' OR identifier CONTAINS 'subtitle'")).count
        QA.log("caption overlay elements \(sub)")
        cap.tap(); settle(1)
        let off = app.buttons.matching(NSPredicate(format: "label == 'Off'")).firstMatch
        QA.log("off exists \(off.exists)")
        if off.exists { off.tap() }
        settle(2); QA.shot("cp3-off")
        QA.log("chip after off: '\(cap.label)' value '\(cap.value ?? "")'")
    }

    func testAutoplayChain() {
        let app = QA.launch(["--uitesting-deeplink-video=jNQXAC9IVRw"])
        let w = QA.element("watch.page", in: app)
        XCTAssertTrue(w.waitForExistence(timeout: 15))
        let title0 = QA.element("watch.title", in: app).label
        QA.log("start title: \(title0)")
        let cd = QA.element("player.autoplayCountdown", in: app)
        let t0 = Date()
        QA.log("countdown appears: \(cd.waitForExistence(timeout: 60)) after \(Date().timeIntervalSince(t0))")
        QA.shot("ap1-countdown"); QA.dumpTree(app, "ap1")
        let t1 = Date()
        var changed = false
        while Date().timeIntervalSince(t1) < 20 {
            let t = QA.element("watch.title", in: app)
            if t.exists && t.label != title0 { changed = true; break }
            settle(0.5)
        }
        QA.log("next video started: \(changed) after \(Date().timeIntervalSince(t1)); title now \(QA.element("watch.title", in: app).label)")
        QA.shot("ap2-next")
        QA.log("error banner \(QA.element("player.errorBanner", in: app).exists)")
    }

    func testWatchChips() {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"])
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 25)
        let fav = QA.element("watch.favoriteButton", in: app)
        for _ in 0..<1 { app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.495)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.495))) }
        QA.log("fav frame \(fav.frame) share frame \(QA.element("watch.shareButton", in: app).frame)"); QA.shot("wc0-scrolled")
        fav.tap(); settle(1)
        QA.shot("wc1-fav"); QA.log("fav label after tap '\(fav.label)' value '\(fav.value ?? "")' sel \(fav.isSelected)")
        let sh = QA.element("watch.shareButton", in: app)
        for _ in 0..<2 { app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.495)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.495))) }
        sh.tap(); settle(1.5)
        QA.shot("wc2-share")
        QA.log("share sheet: \(app.otherElements["ActivityListView"].exists)")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap(); settle(1.5)
        QA.shot("wc3-after-share")
        // unfavorite
        fav.tap(); settle(1)
        QA.shot("wc4-unfav"); QA.log("fav label after untap '\(fav.label)' sel \(fav.isSelected)")
    }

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


    func testSignInRecipe() {
        let app = QA.launch(["--uitesting-tab=account"])
        XCTAssertTrue(QA.element("account.list", in: app).waitForExistence(timeout: 15))
        guard QA.tap("account.signIn", in: app) else { return }
        let open = QA.element("signIn.openPageButton", in: app)
        XCTAssertTrue(open.waitForExistence(timeout: 30))
        open.tap()
        let ok = Self.driveGoogle(QA.safari(), prefix: "si")
        QA.log("google flow ok=\(ok)")
        let back = QA.attach()
        let header = QA.element("account.header", in: back)
        QA.log("signed-in header after \(QA.secondsUntilExists(header, timeout: 60))s")
        QA.shot("si-signed-in")
    }
    func testSignOutTour() {
        let app = QA.launch(["--uitesting-tab=account"])
        QA.tap("account.header", in: app)
        let so = app.buttons["Sign out of this account"].firstMatch
        XCTAssertTrue(so.waitForExistence(timeout: 8))
        so.tap(); settle(2)
        QA.shot("so1-after-signout")
        QA.log("done button exists after signout: \(app.buttons["Done"].exists) sheet nav \(app.navigationBars.allElementsBoundByIndex.map(\.identifier))")
        if app.buttons["Done"].exists { app.buttons["Done"].tap() }
        settle(1); QA.shot("so2-account")
        QA.dumpTree(app, "so2-account")
        for tab in ["featured", "popular", "subscriptions", "search"] {
            QA.tapTab(tab, in: app); settle(3); QA.shot("so3-\(tab)")
            QA.log("\(tab): cards \(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.'")).count) empty=\(QA.element("feed.emptyState", in: app).exists) accountBtn='\(QA.element("feed.accountButton", in: app).label)'")
        }
        QA.tapTab("account", in: app); settle(1)
        for r in ["account.history", "account.favorites", "account.channels"] { QA.tap(r, in: app); settle(2); QA.shot("so4-\(r)"); back(app) }
        QA.log("signed-out rows: watchLater \(QA.element("account.watchLater", in: app).exists) liked \(QA.element("account.liked", in: app).exists) playlists \(QA.element("account.playlists", in: app).exists)")
    }

    func testSignedOutRest() {
        let app = QA.launch(["--uitesting-tab=search"])
        settle(2); QA.shot("so3-search")
        QA.tapTab("account", in: app); settle(1)
        QA.shot("so2b-account")
        for r in ["account.history", "account.favorites", "account.channels"] { QA.tap(r, in: app); settle(2); QA.shot("so4-\(r)"); back(app) }
        QA.log("signed-out rows: watchLater \(QA.element("account.watchLater", in: app).exists) liked \(QA.element("account.liked", in: app).exists) playlists \(QA.element("account.playlists", in: app).exists)")
    }

    func testSleepFire() {
        XCUIDevice.shared.orientation = .portrait
        let app = QA.launch(["--uitesting-deeplink-video=n61ULEU7CO0"])
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 30)
        let mb = app.buttons.matching(identifier: "player.moreButton").firstMatch
        for _ in 0..<5 where !(mb.frame.minX < 380 && mb.frame.minX > 0) { app.buttons["Like"].firstMatch.swipeLeft() }
        QA.log("more frame \(mb.frame)")
        mb.tap()
        let st = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sleep timer'")).firstMatch
        QA.log("sleep row exists \(st.waitForExistence(timeout: 5))")
        st.tap()
        app.buttons["15 min"].firstMatch.tap()
        let setAt = Date()
        QA.log("sleep set 15 min")
        func timeLabel() -> String {
            showControls(app)
            return QA.element("player.currentTimeLabel", in: app).label
        }
        QA.log("t0 \(timeLabel())")
        while Date().timeIntervalSince(setAt) < 15 * 60 + 20 { settle(30) }
        let a = timeLabel(); settle(6); QA.shot("sleep-fired")
        let b = timeLabel()
        QA.log("after timer: \(a) then \(b) (equal = paused) elapsed \(Date().timeIntervalSince(setAt))")
        QA.shot("sleep-fired2")
    }

    func testLongFilterTimes() {
        let app = QA.launch(["--uitesting-tab=search"])
        search(app, "swift tutorial"); _ = QA.firstVideoCard(in: app)
        applyFilter(app, ["Over 20 minutes"], shot: "lf")
        settle(2)
        let durs = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.' AND label CONTAINS ' minute'")).allElementsBoundByIndex.map(\.label)
        QA.log("OVER20 results: \(durs.map { $0.components(separatedBy: ", ").suffix(3).joined(separator: ",") })")
    }
    func testWLMenuAfterSave() {
        let app = QA.launch(["--uitesting-tab=featured"])
        guard QA.firstVideoCard(in: app) != nil else { return }
        let vid = openMenu(app, index: 0)
        QA.log("vid \(vid) menu1 \(menuLabels(app))")
        if app.buttons["Save to Watch later"].exists { _ = tapMenu(app, "Save to Watch later") } else { QA.log("already saved; menu shows Remove?") }
        settle(4)
        openMenu(app, vid: vid)
        QA.log("menu2 \(menuLabels(app))")
        QA.shot("wlm2")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap(); settle(1)
        // cleanup: remove from account watch later
        openAccountRow(app, "account.watchLater")
        let c = QA.element("video.card.\(vid)", in: app)
        if c.waitForExistence(timeout: 10) { c.press(forDuration: 1.0); if app.buttons["Remove from Watch later"].waitForExistence(timeout: 3) { app.buttons["Remove from Watch later"].tap() } }
    }
}
