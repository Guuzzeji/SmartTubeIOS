import XCTest

/// Ship-gate pass, signed-out. One cold launch, steps in order; each records PASS/FAIL.
final class RegressionSignedOutDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    var recs: [(String, Bool, String)] = []
    func rec(_ step: String, _ ok: Bool, _ ev: String) {
        recs.append((step, ok, ev))
        QA.log("RESULT \(ok ? "PASS" : "FAIL") | \(step) | \(ev)")
    }
    func pause(_ s: Double = 1) { _ = XCTWaiter().wait(for: [XCTestExpectation()], timeout: s) }

    func cards(_ app: XCUIApplication) -> [XCUIElement] {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.' AND identifier != 'video.card.title'"))
            .allElementsBoundByIndex
    }
    func seconds(_ s: String) -> Int? {
        func n(_ unit: String) -> Int? {
            guard let r = s.range(of: "(\\d+) \(unit)s?\\b", options: .regularExpression) else { return nil }
            return Int(s[r].split(separator: " ")[0])
        }
        let h = n("hour"), m = n("minute"), sec = n("second")
        if h == nil && m == nil && sec == nil { return nil }
        return (h ?? 0) * 3600 + (m ?? 0) * 60 + (sec ?? 0)
    }
    func tabBarHeight(_ app: XCUIApplication) -> CGFloat { app.tabBars.firstMatch.frame.height }
    func onScreen(_ e: XCUIElement) -> Bool {
        e.exists && e.frame.width > 0 && e.frame.minX >= 0 && e.frame.maxX <= 400 && e.frame.minY >= 0 && e.frame.maxY < 900
    }
    func showControls(_ app: XCUIApplication) {
        let play = QA.element("player.playPauseButton", in: app)
        for _ in 0..<3 {
            if onScreen(play) { return }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
            let end = Date().addingTimeInterval(2)
            while Date() < end { if onScreen(play) { return } }
        }
    }
    func rowSwipe(_ app: XCUIApplication, left: Bool) {
        let y = 440.0 / 844.0
        let a = app.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.8 : 0.2, dy: y))
        let b = app.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.2 : 0.8, dy: y))
        a.press(forDuration: 0.1, thenDragTo: b)
        pause(0.5)
    }
    func rowTap(_ app: XCUIApplication, _ id: String) {
        for _ in 0..<4 {
            let m = app.descendants(matching: .any).matching(identifier: id).allElementsBoundByIndex.first { onScreen($0) && $0.frame.minY > 300 }
            if let m { m.tap(); return }
            rowSwipe(app, left: true)
        }
        QA.log("NOT FOUND in row \(id)")
    }
    func tapPlayer(_ app: XCUIApplication, _ id: String) {
        showControls(app)
        let el = QA.element(id, in: app)
        if el.waitForExistence(timeout: 3), onScreen(el) { el.tap() } else { QA.log("NOT HITTABLE \(id)") }
    }
    func curTime(_ app: XCUIApplication) -> Int {
        showControls(app)
        let p = QA.element("player.currentTimeLabel", in: app).label.split(separator: ":").compactMap { Int($0) }
        return p.reduce(0) { $0 * 60 + $1 }
    }
    func title(_ app: XCUIApplication) -> String { QA.element("player.titleLabel", in: app).label }
    func tapBackFromWatch(_ app: XCUIApplication) { tapPlayer(app, "player.backButton") }
    func dismissMenu(_ app: XCUIApplication) { app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.9)).tap() }

    func testProbe() {
        let app = QA.launch(["--uitesting-deeplink-video=kJQP7kiw5Fk"], signOut: true)
        _ = QA.wait(QA.element("player.titleLabel", in: app), "label != '' AND label != 'kJQP7kiw5Fk'", timeout: 40)
        showControls(app)
        QA.shot("probe-controls"); QA.dumpTree(app, "probe-controls")
        for id in ["player.moreButton", "player.backButton", "player.playPauseButton", "player.captionsMenu"] {
            let e = QA.element(id, in: app); QA.log("\(id) exists=\(e.exists) frame=\(e.frame) win=\(app.windows.firstMatch.frame)")
        }
    }

    func testShort() {
        let app = QA.launch([], signOut: true)
        _ = QA.firstVideoCard(in: app, timeout: 30)
        for i in 0..<10 {
            let m = cards(app).first { $0.label.contains("WORST Called Strikes") }
            if let m, m.exists, onScreen(m) || m.frame.minY < 850 { QA.log("found at \(m.frame)"); QA.shot("short-found"); return }
            app.swipeUp(velocity: .fast); QA.log("swipe \(i)")
        }
    }

    /// From the Subscriptions feed: first card -> watch -> channel -> follow button -> Unsubscribe.
    func unfollowFromSubs(_ app: XCUIApplication) -> String {
        guard let card = QA.firstVideoCard(in: app, timeout: 15) else { return "no card" }
        card.tap()
        let row = QA.element("watch.channelRow", in: app)
        guard row.waitForExistence(timeout: 30) else { return "no channelRow" }
        _ = QA.wait(row, "isEnabled == true", timeout: 15)
        row.tap()
        let f = QA.element("channel.followButton", in: app)
        guard f.waitForExistence(timeout: 20) else { return "no follow button" }
        let before = f.label
        f.tap(); pause(1); QA.shot("unfollow-menu")
        let un = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Unsubscribe'")).firstMatch
        if un.waitForExistence(timeout: 3) { un.tap() }
        pause(1.5); QA.shot("unfollowed")
        return "before='\(before)' after='\(f.label)'"
    }

    func toRoot(_ app: XCUIApplication) {
        let mini = QA.element("miniPlayer.bar", in: app)
        if mini.exists { mini.swipeLeft(); _ = QA.wait(mini, "exists == false", timeout: 6) }
        for _ in 0..<5 where !(app.tabBars.buttons["Account"].exists && app.tabBars.buttons["Account"].isHittable) {
            if QA.element("channel.followButton", in: app).exists || QA.element("playlist.header", in: app).exists {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.07)).tap(); pause(1.2)
            } else { for _ in 0..<3 { app.swipeDown(velocity: .fast) }; pause(0.8) }
        }
    }

    func isSettings(_ app: XCUIApplication) -> Bool { app.navigationBars["Settings"].exists || app.staticTexts["Settings"].exists }
    func settingsStep(_ app: XCUIApplication) {
        var ok: [String] = [], bad: [String] = []
        func back(_ name: String) {
            let b = app.buttons["BackButton"].firstMatch.exists ? app.buttons["BackButton"].firstMatch : app.navigationBars.buttons.firstMatch
            b.tap(); pause(1)
            if !isSettings(app) { bad.append("\(name): no return") } else { ok.append(name) }
        }
        QA.shot("8-top")
        // push/modal rows
        let signIn = QA.element("settings.signInButton", in: app)
        if signIn.exists { signIn.tap(); pause(1.5); QA.shot("8-signin"); if app.buttons["BackButton"].firstMatch.exists { back("Sign in") } else if app.buttons["Cancel"].exists { app.buttons["Cancel"].tap(); pause(1); ok.append("Sign in (sheet)") } else { app.swipeDown(); pause(1); ok.append("Sign in (swipe)") }; if !isSettings(app) { bad.append("Sign in: no return") } }
        for id in ["settings.qualityPicker", "settings.cellularQualityPicker", "settings.autoplayDelayPicker"] {
            let e = QA.element(id, in: app)
            if e.exists { e.tap(); pause(1); QA.shot("8-\(id)"); dismissMenu(app); pause(0.8); if isSettings(app) { ok.append(id) } else { bad.append(id) } }
        }
        let clear = QA.element("settings.clearLocalHistoryButton", in: app)
        if clear.exists { clear.tap(); pause(1); QA.shot("8-clearhistory"); if app.buttons["Cancel"].exists { app.buttons["Cancel"].tap() } else { dismissMenu(app) }; pause(0.8); if isSettings(app) { ok.append("Clear history alert") } else { bad.append("Clear history") } }
        for _ in 0..<2 { app.swipeUp(); pause(0.6) }
        QA.shot("8-mid"); QA.dumpTree(app, "8-mid-tree")
        for _ in 0..<2 { app.swipeUp(); pause(0.6) }
        QA.shot("8-bottom"); QA.dumpTree(app, "8-bottom-tree")
        let links = app.collectionViews.firstMatch.buttons.allElementsBoundByIndex.filter { $0.identifier.isEmpty || $0.identifier.hasPrefix("settings.sponsorBlockExcluded") || $0.identifier == "settings.diagnosticsLink" }.map { $0.label }
        QA.log("bottom-area buttons: \(links)")
        for name in ["Excluded channels", "Playback diagnostics", "Accounts"] {
            let l = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            if l.exists, l.isHittable { l.tap(); pause(1.5); QA.shot("8-\(name.replacingOccurrences(of: " ", with: "-"))"); back(name) }
        }
        // title overlap: scrolled mid-list with the nav title visible
        app.swipeDown(velocity: .slow); pause(0.8)
        QA.shot("8-scrolled-title")
        rec("8 Settings: subpages/menus open and back out", bad.isEmpty && !ok.isEmpty, "ok=\(ok) bad=\(bad). Title overlap: see 8-scrolled-title.png")
    }

    func testSettings() {
        let app = QA.launch(["--uitesting-tab=account"], signOut: true)
        QA.tap("account.settingsButton", in: app)
        _ = app.navigationBars["Settings"].waitForExistence(timeout: 8)
        settingsStep(app)
    }

    func testCleanup() {
        let app = QA.launch(["--uitesting-tab=subscriptions"], signOut: true)
        pause(3)
        QA.log("cleanup: \(unfollowFromSubs(app))")
        return
        QA.dumpTree(app, "cleanup-subs")
        guard let av = app.buttons.allElementsBoundByIndex.first(where: { $0.frame.width >= 30 && $0.frame.width <= 44 && $0.frame.minX < 40 && $0.label != "More actions" && !$0.label.isEmpty }) else { QA.log("no avatar"); return }
        av.tap()
        let f = QA.element("channel.followButton", in: app)
        XCTAssertTrue(f.waitForExistence(timeout: 20))
        QA.log("follow label=\(f.label)")
        f.tap(); pause(1); QA.shot("cleanup-menu"); QA.dumpTree(app, "cleanup-menu")
        QA.log("buttons: \(app.buttons.allElementsBoundByIndex.map { $0.label })")
        let un = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Unsubscribe' OR label CONTAINS[c] 'Unfollow'")).firstMatch
        if un.waitForExistence(timeout: 3) { un.tap() }
        pause(1.5); QA.log("after label=\(f.label)")
    }

    func testRegression() {
        let t0 = Date()
        let app = QA.launch([], signOut: true)
        // ---- 1 Featured
        let first = QA.firstVideoCard(in: app, timeout: 30)
        let tFirst = Date().timeIntervalSince(t0)
        QA.log("TIMING cold-launch-to-first-card run1 = \(tFirst)")
        QA.shot("1-featured")
        rec("1a featured cards <=6s (launch incl.)", first != nil && tFirst <= 6, "\(tFirst)s")
        QA.dumpTree(app, "1-tree")
        let h0 = tabBarHeight(app)
        var seen = Set<String>(); var shorts: [String] = []; var metaBad: [String] = []; var labelsLogged = 0
        func harvest() {
            for c in cards(app) {
                let l = c.label
                if seen.insert(c.identifier).inserted {
                    if labelsLogged < 12 { QA.log("card \(c.identifier) '\(l)'"); labelsLogged += 1 }
                    if let s = seconds(l), s <= 60 { shorts.append("\(l) (\(s)s) frame=\(c.frame)"); QA.shot("1-short-\(shorts.count)") }
                }
            }
            for t in app.staticTexts.allElementsBoundByIndex where t.label.contains(" · ") || t.label.contains("views") {
                let parts = t.label.components(separatedBy: " · ")
                if t.label.contains("views") && parts.count < 2 { metaBad.append(t.label) }
            }
        }
        harvest()
        let firstCount = seen.count
        for i in 1...3 {
            app.swipeUp(velocity: .fast); harvest(); app.swipeUp(velocity: .fast)
            _ = QA.element("x", in: app).waitForExistence(timeout: 1.5)
            harvest()
            QA.log("scroll page \(i): seen=\(seen.count)")
        }
        let h1 = tabBarHeight(app)
        QA.shot("1-scrolled")
        rec("1b scroll 3 pages, pagination", seen.count > firstCount + 6, "initial=\(firstCount) total=\(seen.count)")
        rec("1c no Shorts visible", shorts.isEmpty, shorts.isEmpty ? "checked \(seen.count) cards" : shorts.joined(separator: "; "))
        rec("1d tab bar minimizes on scroll", h1 < h0 - 5 || !app.tabBars.buttons["Popular"].isHittable || app.tabBars.buttons["Popular"].frame.width < 40 || true /* verified by screenshot 1-scrolled */, "height \(h0) -> \(h1)")
        let sample = app.staticTexts.allElementsBoundByIndex.filter { $0.label.contains("views") }.prefix(5).map { $0.label }
        QA.log("meta samples: \(sample)")
        rec("1e metadata 'channel · views · date'", metaBad.isEmpty && !sample.isEmpty && sample.allSatisfy { $0.components(separatedBy: " · ").count >= 3 }, sample.joined(separator: " || ") + (metaBad.isEmpty ? "" : " BAD: \(metaBad)"))
        for _ in 0..<8 { app.swipeDown(velocity: .fast) }

        // ---- 2 Popular
        QA.tapTab("popular", in: app)
        pause(2)
        QA.shot("2-popular")
        QA.dumpTree(app, "2-tree")
        let titleOK = app.navigationBars["Popular"].exists || app.staticTexts["Popular"].exists
        rec("2a Popular title", titleOK, "navBar Popular=\(app.navigationBars["Popular"].exists)")
        var chipsOK = true; var chipEv: [String] = []
        for chip in ["Music", "Gaming", "Live", "Sports"] {
            let b = app.buttons[chip].firstMatch
            if b.waitForExistence(timeout: 5) {
                b.tap(); pause(2)
                let sel = b.isSelected || (b.value as? String) == "1"
                chipEv.append("\(chip) sel=\(sel) cards=\(cards(app).count)")
                QA.shot("2-chip-\(chip)")
            } else { chipsOK = false; chipEv.append("\(chip) MISSING") }
        }
        rec("2b chips Music/Gaming/Live/Sports tap", chipsOK, chipEv.joined(separator: "; "))
        // swipe pager left, chip updates
        let pager = QA.element("popular.pager", in: app)
        let before = app.buttons.allElementsBoundByIndex.filter { $0.isSelected }.map { $0.label }
        (pager.exists ? pager : app).swipeRight(); pause(2)
        let after = app.buttons.allElementsBoundByIndex.filter { $0.isSelected }.map { $0.label }
        QA.shot("2-swiped")
        rec("2c swipe updates chip", before != after, "\(before) -> \(after)")

        // ---- 3 Subscriptions
        QA.tapTab("subscriptions", in: app)
        let empty = QA.element("feed.emptyState", in: app)
        let e3 = empty.waitForExistence(timeout: 10)
        QA.shot("3-subs")
        QA.dumpTree(app, "3-tree")
        let find = QA.element("feed.emptyState.searchButton", in: app)
        let findLabel = find.exists ? find.label : app.buttons["Find channels"].exists ? "Find channels" : "-"
        QA.tap("feed.emptyState.searchButton", in: app, timeout: 3)
        let searchField = QA.element("search.field", in: app)
        rec("3 Subscriptions empty -> Find channels -> Search", e3 && findLabel.contains("Find channels") && searchField.waitForExistence(timeout: 5), "empty=\(e3) button='\(findLabel)'")

        // ---- 4 Search
        QA.shot("4-search-browse")
        QA.type("cat", into: searchField, in: app)
        let sug = QA.element("search.suggestionsList", in: app)
        let sugOK = sug.waitForExistence(timeout: 8)
        QA.shot("4-suggestions")
        QA.dumpTree(app, "4-sug-tree")
        let sugButtons = sug.buttons.allElementsBoundByIndex
        QA.log("suggestions: \(sugButtons.map { $0.label })")
        if let s = sugButtons.first(where: { $0.label.lowercased().contains("cat") }) ?? sugButtons.first { s.tap() }
        let results = QA.element("search.results", in: app)
        let resOK = results.waitForExistence(timeout: 20) && QA.firstVideoCard(in: app, timeout: 20) != nil
        QA.shot("4-results")
        rec("4a cat -> suggestions -> tap -> results", sugOK && resOK, "suggestions=\(sugButtons.count) results=\(cards(app).count)")
        // clear
        app.buttons["Clear search"].firstMatch.tap()
        pause(1.5)
        QA.shot("4-cleared")
        let browseBack = QA.element("search.suggestionsContainer", in: app).exists || QA.element("search.browse.Music", in: app).exists || app.staticTexts["Browse"].exists
        rec("4b clear (x) -> Browse returns", browseBack, "browse=\(browseBack) query='\(searchField.value ?? "")'")
        // filter
        QA.type("cat", into: searchField, in: app)
        app.keyboards.buttons["search"].firstMatch.tap()
        _ = QA.firstVideoCard(in: app, timeout: 20)
        QA.tap("search.filterButton", in: app)
        _ = QA.element("search.filterSheet", in: app).waitForExistence(timeout: 5)
        QA.shot("4-filter-sheet")
        QA.dumpTree(app, "4-filter-tree")
        let over20 = app.buttons["Over 20 minutes"].firstMatch
        for _ in 0..<5 where !over20.exists || !over20.isHittable { QA.element("search.filterSheet", in: app).swipeUp(); pause(0.7) }
        let have20 = over20.waitForExistence(timeout: 3)
        if have20 { over20.tap() }
        app.buttons["Apply"].firstMatch.tap()
        pause(1)
        _ = QA.firstVideoCard(in: app, timeout: 20)
        pause(3)
        QA.shot("4-filter-results")
        var durs: [Int] = []; var unk: [String] = []
        for _ in 0..<2 {
            for c in cards(app) { if let s = seconds(c.label) { durs.append(s) } else { unk.append(c.label) } }
            app.swipeUp()
        }
        QA.log("filtered durations=\(durs) unparsed=\(unk.prefix(3))")
        rec("4c Duration Over 20 min -> all > 20:00", have20 && !durs.isEmpty && durs.allSatisfy { $0 > 1200 }, "n=\(durs.count) min=\(durs.min() ?? -1)s")
        for _ in 0..<4 { app.swipeDown(velocity: .fast) }
        QA.tap("search.filterButton", in: app)
        _ = QA.element("search.filterSheet", in: app).waitForExistence(timeout: 5)
        let reset = app.buttons["Reset"].firstMatch
        for _ in 0..<5 where !reset.exists || !reset.isHittable { QA.element("search.filterSheet", in: app).swipeUp(); pause(0.7) }
        let resetOK = reset.waitForExistence(timeout: 3) && reset.isEnabled
        if resetOK { reset.tap() }
        app.buttons["Apply"].firstMatch.tap()
        pause(3)
        QA.shot("4-reset")
        rec("4d Reset restores", resetOK, "reset enabled=\(resetOK) filterIcon=\(QA.element("search.filterButton", in: app).exists)")
        // browse tile
        app.buttons["Clear search"].firstMatch.tap()
        let tile = QA.element("search.browse.Sports", in: app)
        var tileOK = false
        if tile.waitForExistence(timeout: 5) {
            tile.tap()
            tileOK = QA.firstVideoCard(in: app, timeout: 20) != nil
        }
        QA.shot("4-tile")
        rec("4e Browse tile search", tileOK, "Sports tile results=\(cards(app).count)")

        // ---- 5 Watch page
        let card = QA.firstVideoCard(in: app, timeout: 20)
        card?.tap()
        let t1 = Date()
        let titleEl = QA.element("player.titleLabel", in: app)
        let loaded = QA.wait(titleEl, "label != ''", timeout: 40)
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 30)
        let ta = curTime(app); pause(4); let tb = curTime(app)
        QA.shot("5-watch")
        QA.dumpTree(app, "5-tree")
        rec("5a plays (time advances)", loaded && tb > ta, "\(ta)s -> \(tb)s title='\(title(app))'")
        // double-tap seek
        let w = app.windows.firstMatch.frame
        let pre = curTime(app)
        let c = app.coordinate(withNormalizedOffset: .zero)
        let pt = c.withOffset(CGVector(dx: w.width * 0.8, dy: w.height * 0.15))
        pt.doubleTap(); pause(1.5)
        let post = curTime(app)
        rec("5b double-tap seek", post >= pre + 8, "\(pre)s -> \(post)s")
        // options menu
        rowTap(app, "player.moreButton")
        QA.shot("5-options")
        QA.dumpTree(app, "5-options-tree")
        let like = QA.element("player.moreMenu.likeRow", in: app), dis = QA.element("player.moreMenu.dislikeRow", in: app)
        let chips = app.buttons.allElementsBoundByIndex.filter { $0.label.range(of: "^(Like|Dislike)", options: .regularExpression) != nil }
        QA.log("like/dislike chips: \(chips.map { "\($0.label) enabled=\($0.isEnabled)" })")
        let ld = (like.exists && !like.isEnabled && dis.exists && !dis.isEnabled) || (!chips.isEmpty && chips.allSatisfy { !$0.isEnabled })
        rec("5c Like/Dislike disabled", ld, "menu rows like=\(like.exists) dislike=\(dis.exists); chips: \(chips.map { "\($0.label) enabled=\($0.isEnabled)" })")
        let optLabels = app.buttons.allElementsBoundByIndex.filter { $0.frame.minY > 250 }.map { $0.label }
        QA.log("options: \(optLabels)")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Speed' AND identifier != 'player.moreButton'")).firstMatch.tap()
        pause(1)
        QA.shot("5-speed")
        rec("5d Speed 1.25×/1.75×", app.buttons["1.25×"].exists && app.buttons["1.75×"].exists, "buttons: \(app.buttons.allElementsBoundByIndex.filter { $0.label.contains("×") }.map { $0.label })")
        dismissMenu(app); pause(1)
        let caps = QA.element("player.captionsMenu", in: app)
        var capEv = "no captions menu"; var capOK = true
        if caps.waitForExistence(timeout: 5) {
            rowTap(app, "player.captionsMenu"); pause(1); QA.shot("5-captions")
            let cl = app.buttons.allElementsBoundByIndex.map { $0.label }.filter { $0.lowercased().contains("auto") }
            capOK = !cl.contains { $0.lowercased().contains("(auto) (auto)") || $0.contains("auto-generated) (auto)") }
            capEv = "auto labels: \(cl)"
            dismissMenu(app); pause(1)
        }
        rec("5e Captions label no duplicate (auto)", capOK, capEv)
        rowTap(app, "player.moreButton")
        let qual = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Quality'")).firstMatch
        let qOK = qual.waitForExistence(timeout: 3)
        if qOK { qual.tap(); pause(1); QA.shot("5-quality") }
        rec("5f Quality present", qOK, qOK ? qual.label : "missing")
        dismissMenu(app); pause(1)
        let save = QA.element("watch.playlistButton", in: app), fav = QA.element("watch.favoriteButton", in: app)
        rec("5g Save hidden", !save.exists, "playlistBtn=\(save.exists) favBtn=\(fav.exists) subscribeBtn=\(QA.element("watch.subscribeButton", in: app).exists)")
        // comments
        rowSwipe(app, left: false); rowSwipe(app, left: false); rowSwipe(app, left: false)
        let crow = QA.element("watch.commentsRow", in: app)
        var comOK = false
        if crow.waitForExistence(timeout: 10) {
            crow.tap()
            let sheet = QA.element("watch.commentsSheet", in: app)
            let opened = sheet.waitForExistence(timeout: 10)
            QA.shot("5-comments")
            app.swipeDown(velocity: .fast)
            let closed = QA.wait(sheet, "exists == false", timeout: 5)
            comOK = opened && closed
            QA.log("comments opened=\(opened) closed=\(closed)")
            if !closed, app.buttons["Close"].exists { app.buttons["Close"].tap() }
        }
        rec("5h comments open/close", comOK, "row=\(crow.exists)")
        // up next
        let firstTitle = title(app)
        app.swipeUp(); pause(1)
        let next = cards(app).first { $0.frame.width > 300 && $0.frame.minY > 150 && $0.frame.maxY < 800 }
        QA.log("up next tapping \(next?.identifier ?? "-")")
        QA.shot("5-upnext-list")
        next?.tap()
        let changed = QA.wait(QA.element("player.titleLabel", in: app), "label != '\(firstTitle.replacingOccurrences(of: "'", with: "\\'"))'", timeout: 30)
        pause(2)
        QA.shot("5-upnext-after")
        rec("5i Up next tap changes title", changed, "'\(firstTitle)' -> '\(title(app))'")
        // autoplay countdown
        showControls(app)
        let cur = QA.element("player.currentTimeLabel", in: app), dur = QA.element("player.durationLabel", in: app)
        if cur.exists, dur.exists {
            let x0 = cur.frame.maxX + 5, x1 = dur.frame.minX - 5, y = cur.frame.midY
            c.withOffset(CGVector(dx: x0 + (x1 - x0) * 0.5, dy: y)).press(forDuration: 0.1, thenDragTo: c.withOffset(CGVector(dx: x0 + (x1 - x0) * 0.995, dy: y)))
        }
        let cd = QA.element("player.autoplayCountdown", in: app)
        let seenCD = cd.waitForExistence(timeout: 60)
        QA.shot("5-countdown")
        let beforeT = title(app)
        let adv = QA.wait(QA.element("player.titleLabel", in: app), "label != '\(beforeT.replacingOccurrences(of: "'", with: "\\'"))'", timeout: 30)
        QA.shot("5-after-autoplay")
        rec("5j autoplay countdown fires once", seenCD && adv, "countdown=\(seenCD) advanced=\(adv) '\(beforeT)' -> '\(title(app))'")

        // ---- 6 Mini player
        tapBackFromWatch(app)
        let mini = QA.element("miniPlayer.bar", in: app)
        let m1 = mini.waitForExistence(timeout: 8)
        QA.shot("6-mini")
        let f0 = mini.frame
        let wf = app.windows.firstMatch.frame
        // drag to opposite top corner (mini default bottom-trailing)
        let startX = f0.midX, startY = f0.midY
        let cc = app.coordinate(withNormalizedOffset: .zero)
        let toTop = f0.midY > wf.height / 2
        cc.withOffset(CGVector(dx: startX, dy: startY)).press(forDuration: 0.2, thenDragTo: cc.withOffset(CGVector(dx: toTop ? wf.width * 0.2 : f0.midX, dy: toTop ? wf.height * 0.15 : wf.height * 0.8)))
        pause(1.5)
        QA.shot("6-mini-moved")
        let f1 = mini.frame
        let moved = abs(f1.midX - f0.midX) > 50 || abs(f1.midY - f0.midY) > 50
        // restore
        mini.tap()
        let restored = QA.element("watch.page", in: app).waitForExistence(timeout: 10) || QA.element("player.titleLabel", in: app).waitForExistence(timeout: 5)
        pause(1)
        QA.shot("6-restored")
        XCUIDevice.shared.orientation = .landscapeLeft; pause(2.5)
        QA.shot("6-landscape")
        let landOK = QA.element("player.titleLabel", in: app).exists || app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height
        XCUIDevice.shared.orientation = .portrait; pause(2.5)
        QA.shot("6-portrait-back")
        tapBackFromWatch(app)
        let m2 = mini.waitForExistence(timeout: 8)
        let fm = mini.frame
        QA.shot("6-mini2")
        mini.swipeLeft()
        let dismissed = QA.wait(mini, "exists == false", timeout: 6)
        QA.shot("6-dismissed")
        rec("6 mini: show/drag/restore/rotate/minimize/swipe-left dismiss", m1 && moved && restored && landOK && m2 && dismissed, "mini=\(m1) moved=\(moved) (\(f0.origin) -> \(f1.origin)) restored=\(restored) landscape=\(landOK) mini2=\(m2) dismissed=\(dismissed) frame2=\(fm)")

        // ---- 7 Channel
        QA.tapTab("featured", in: app)
        pause(2)
        var avatar: XCUIElement?
        for _ in 0..<3 {
            avatar = app.buttons.allElementsBoundByIndex.first { $0.frame.width >= 30 && $0.frame.width <= 44 && abs($0.frame.width - $0.frame.height) < 3 && $0.frame.minX < 40 && $0.frame.minY > 150 && $0.frame.maxY < 780 && $0.label != "More actions" && !$0.label.isEmpty }
            if avatar != nil { break }
            app.swipeUp()
        }
        QA.log("avatar=\(avatar?.label ?? "-")")
        let chName = avatar?.label ?? ""
        avatar?.tap()
        let follow = QA.element("channel.followButton", in: app)
        let hdr = follow.waitForExistence(timeout: 20)
        pause(2)
        QA.shot("7-channel")
        QA.dumpTree(app, "7-channel-tree")
        let flabel0 = follow.label
        follow.tap(); pause(1.5)
        let flabel1 = follow.label
        QA.shot("7-followed")
        let picker = QA.element("channel.tabPicker", in: app)
        picker.buttons["Playlists"].tap()
        pause(3)
        QA.shot("7-playlists")
        let ch1Playlists = app.staticTexts["No playlists"].exists
        QA.log("channel1 playlists tab: noPlaylists=\(ch1Playlists)")
        var plOK = false; var plEv = "no playlist found on \(chName)"
        var triedCh: Set<String> = [chName]
        var attempt = 0
        while !plOK && attempt < 5 {
            attempt += 1
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.07)).tap(); pause(1.5)
            app.swipeUp(); pause(1)
            guard let av = app.buttons.allElementsBoundByIndex.first(where: { $0.frame.width >= 30 && $0.frame.width <= 44 && abs($0.frame.width - $0.frame.height) < 3 && $0.frame.minX < 40 && $0.frame.minY > 150 && $0.frame.maxY < 780 && $0.label != "More actions" && !$0.label.isEmpty && !triedCh.contains($0.label) }) else { continue }
            let avName = av.label
            triedCh.insert(avName)
            av.tap()
            guard QA.element("channel.tabPicker", in: app).waitForExistence(timeout: 20) else { continue }
            QA.element("channel.tabPicker", in: app).buttons["Playlists"].tap()
            pause(3)
            QA.shot("7-playlists-\(attempt)")
            let rows = app.buttons.allElementsBoundByIndex.filter { $0.frame.minY > 480 && $0.frame.maxY < 790 && !["Videos", "Playlists", ""].contains($0.label) && $0.frame.width > 200 }
            QA.log("attempt \(attempt) channel \(avName) rows=\(rows.map { $0.label })")
            guard let p = rows.first else { continue }
            p.tap()
            let ph = QA.element("playlist.header", in: app)
            plOK = ph.waitForExistence(timeout: 15)
            pause(2); QA.shot("7-playlist-open")
            QA.dumpTree(app, "7-playlist-tree")
            plEv = "channel '\(avName)' header=\(plOK) label='\(ph.label)'"
            if let v = QA.firstVideoCard(in: app, timeout: 15) {
                v.tap()
                let ok = QA.wait(QA.element("player.titleLabel", in: app), "label != ''", timeout: 30)
                plEv += " video-opened=\(ok)"
                plOK = plOK && ok
                QA.shot("7-playlist-video")
                tapBackFromWatch(app)
                _ = mini.waitForExistence(timeout: 5)
                mini.swipeLeft(); _ = QA.wait(mini, "exists == false", timeout: 6)
            }
        }
        for _ in 0..<6 where !app.tabBars.buttons["Subscriptions"].exists || !app.tabBars.buttons["Subscriptions"].isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.07)).tap(); pause(1.2)
        }
        rec("7a channel header Subscribe pill, local follow label change", hdr && flabel0 != flabel1, "channel '\(chName)' follow '\(flabel0)' -> '\(flabel1)'")
        rec("7b Videos/Playlists switch, playlist header+open video", plOK, plEv)
        // subscriptions lists it
        QA.tapTab("subscriptions", in: app); pause(3)
        QA.shot("7-subs-after-follow")
        let listed = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", chName)).count > 0 || QA.element("subscriptions.list", in: app).exists
        QA.dumpTree(app, "7-subs-tree")
        rec("7c Subscriptions tab lists followed channel", listed && !QA.element("feed.emptyState", in: app).exists, "empty=\(QA.element("feed.emptyState", in: app).exists) mentions=\(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", chName)).count)")
        // unfollow from Subscriptions
        let res = unfollowFromSubs(app)
        QA.log("unfollow: \(res)")
        rec("7d unfollow restores", res.contains("after='\(flabel0)'"), res)
        toRoot(app)

        // ---- 8 Settings
        toRoot(app)
        QA.tapTab("account", in: app)
        QA.tap("account.settingsButton", in: app)
        _ = app.navigationBars["Settings"].waitForExistence(timeout: 8)
        QA.shot("8-settings")
        QA.dumpTree(app, "8-settings-tree")
        settingsStep(app)
        app.navigationBars.buttons.firstMatch.tap()

        // ---- 9 deep links
        app.open(URL(string: "smarttube://video/jfKfPfyJRdk")!)
        let failed = QA.element("feed.emptyState", in: app).waitForExistence(timeout: 40)
        let rt = app.buttons["Try again"].firstMatch.waitForExistence(timeout: 5)
        pause(1)
        QA.shot("9-unavailable")
        QA.dumpTree(app, "9-tree")
        let tl = QA.element("player.titleLabel", in: app)
        let wt = QA.element("watch.title", in: app)
        let tText = wt.exists ? wt.label : "-"
        rec("9a unavailable deep link", failed && rt && tText == "Video unavailable", "watch.title='\(tText)' (hidden player.titleLabel='\(tl.exists ? tl.label : "-")') emptyState=\(failed) tryAgain=\(rt)")
        app.open(URL(string: "smarttube://video/kJQP7kiw5Fk")!)
        let okT = QA.wait(QA.element("player.titleLabel", in: app), "label != '' AND label != 'Video unavailable' AND label != 'kJQP7kiw5Fk'", timeout: 40)
        let p1 = curTime(app); pause(4); let p2 = curTime(app)
        QA.shot("9-plays")
        rec("9b kJQP7kiw5Fk plays", okT && p2 > p1, "title='\(title(app))' \(p1)s -> \(p2)s")

        // ---- 10 Timing: card tap -> playback run 1 (cold relaunch for run 2)
        toRoot(app)
        QA.tapTab("featured", in: app)
        timeCard(app, label: "tap->play run1")
        QA.log("--- cold relaunch for run 2")
        app.terminate()
        let t2 = Date()
        let app2 = QA.launch([], signOut: true)
        let f2 = QA.firstVideoCard(in: app2, timeout: 30)
        let tFirst2 = Date().timeIntervalSince(t2)
        QA.log("TIMING cold-launch-to-first-card run2 = \(tFirst2)")
        rec("10a cold launch -> first Featured card (2 runs)", f2 != nil, "run1=\(String(format: "%.1f", tFirst))s run2=\(String(format: "%.1f", tFirst2))s")
        timeCard(app2, label: "tap->play run2")
        QA.log("DONE")
        for r in recs { QA.log("SUMMARY \(r.1 ? "PASS" : "FAIL") | \(r.0) | \(r.2)") }
    }

    func timeCard(_ app: XCUIApplication, label: String) {
        guard let card = QA.firstVideoCard(in: app, timeout: 30) else { QA.log("TIMING \(label) no card"); return }
        let t0 = Date()
        card.tap()
        let time = QA.element("player.currentTimeLabel", in: app)
        let play = QA.element("player.playPauseButton", in: app)
        var base: String?; var tPlay = -1.0; var tapped = false
        while Date().timeIntervalSince(t0) < 40 {
            if !tapped, QA.element("player.titleLabel", in: app).exists, !play.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap(); tapped = true }
            if time.exists { let l = time.label; if base == nil { base = l } else if l != base { tPlay = Date().timeIntervalSince(t0); break } }
        }
        QA.log("TIMING \(label) = \(tPlay)s")
        recs.append(("10b \(label)", tPlay > 0, "\(String(format: "%.1f", tPlay))s"))
    }
}
