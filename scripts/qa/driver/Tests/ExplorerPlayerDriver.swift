import XCTest

final class ExplorerPlayerDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func openVideo(_ id: String, slow: Bool = false) -> XCUIApplication {
        let app = QA.launch(["--uitesting-deeplink-video=\(id)"], slow: slow, signOut: true)
        return app
    }

    func testTree() {
        let app = openVideo("dQw4w9WgXcQ")
        let page = QA.element("watch.page", in: app)
        let t = QA.secondsUntilExists(page)
        QA.log("watch.page after \(t)s")
        let play = QA.element("player.playPauseButton", in: app)
        QA.log("controls visible: \(play.waitForExistence(timeout: 3))")
        QA.shot("tree-1")
        QA.dumpTree(app, "tree-watch")
        app.swipeUp()
        QA.shot("tree-2")
        QA.dumpTree(app, "tree-watch-scrolled")
    }

    func playerFrame(_ app: XCUIApplication) -> XCUIElement { QA.element("watch.page", in: app) }

    func testControls() {
        let app = openVideo("dQw4w9WgXcQ")
        let start = Date()
        _ = QA.element("watch.page", in: app).waitForExistence(timeout: 20)
        // tap video area to show controls
        let vid = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        vid.tap()
        let play = QA.element("player.playPauseButton", in: app)
        QA.log("controls appear \(QA.secondsUntilExists(play, timeout: 5))s after tap; total since launch \(Date().timeIntervalSince(start))")
        QA.shot("ctl-1-shown")
        QA.dumpTree(app, "ctl-tree")
        for id in ["player.currentTimeLabel","player.durationLabel","player.progressBar","player.previousVideoButton","player.nextVideoButton","player.landscapeLockButton","player.moreButton","player.captionsMenu","player.airPlayButton","player.backButton"] {
            let e = QA.element(id, in: app)
            QA.log("\(id) exists=\(e.exists) enabled=\(e.isEnabled) label=\(e.label) value=\(e.value ?? "")")
        }
        // pause
        play.tap()
        QA.log("after tap label=\(play.label)")
        QA.shot("ctl-2-paused")
        play.tap()
        QA.log("after 2nd tap label=\(play.label)")
        // auto hide
        let t0 = Date()
        let hidden = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: play)], timeout: 15) == .completed
        QA.log("autohide=\(hidden) after \(Date().timeIntervalSince(t0))s")
        QA.shot("ctl-3-hidden")
    }

    func showControls(_ app: XCUIApplication) {
        let play = QA.element("player.playPauseButton", in: app)
        if !play.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap() }
        _ = play.waitForExistence(timeout: 5)
    }

    func testMenus() {
        let app = openVideo("dQw4w9WgXcQ")
        _ = QA.element("watch.page", in: app).waitForExistence(timeout: 20)
        showControls(app)
        QA.tap("player.moreButton", in: app)
        QA.shot("menu-1-more")
        QA.dumpTree(app, "menu-more-tree")
        for name in ["Speed", "Quality", "Audio track", "Sleep timer", "Audio only"] {
            let b = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", name)).firstMatch
            QA.log("menu item \(name) exists=\(b.exists)")
        }
        // submenus
        let speed = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Speed'")).element(boundBy: 1)
        _ = speed
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Speed'")).firstMatch.tap()
        QA.shot("menu-2-speed")
        QA.dumpTree(app, "menu-speed-tree")
    }

    func testSheets() {
        let app = openVideo("dQw4w9WgXcQ")
        _ = QA.element("watch.page", in: app).waitForExistence(timeout: 20)
        QA.tap("watch.description", in: app)
        QA.shot("sheet-1-desc")
        QA.dumpTree(app, "sheet-desc-tree")
        if app.buttons["Done"].waitForExistence(timeout: 3) { app.buttons["Done"].tap() }
        QA.tap("watch.commentsRow", in: app)
        let sheet = QA.element("watch.commentsSheet", in: app)
        QA.log("comments sheet \(QA.secondsUntilExists(sheet, timeout: 15))s")
        QA.shot("sheet-2-comments")
        QA.dumpTree(app, "sheet-comments-tree")
        app.swipeUp()
        QA.shot("sheet-3-comments-scrolled")
        if app.buttons["Done"].exists { app.buttons["Done"].tap() }
        // favorite
        let fav = QA.element("watch.favoriteButton", in: app)
        fav.tap(); QA.log("fav label after tap: \(fav.label)")
        QA.shot("sheet-4-fav")
        fav.tap(); QA.log("fav label after 2nd tap: \(fav.label)")
        // like disabled
        let like = app.buttons["Like"].firstMatch
        QA.log("like enabled=\(like.isEnabled)")
        QA.element("watch.shareButton", in: app).tap()
        QA.shot("sheet-5-share")
        QA.dumpTree(app, "sheet-share-tree")
    }

    func scrollChips(_ app: XCUIApplication) {
        QA.element("watch.commentsRow", in: app).swipeLeft()
    }

    func testChipsAndDesc() {
        let app = openVideo("dQw4w9WgXcQ")
        _ = QA.element("watch.page", in: app).waitForExistence(timeout: 20)
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 15)
        QA.tap("watch.description", in: app)
        let done = app.buttons["Done"].firstMatch
        QA.log("desc sheet done exists=\(done.waitForExistence(timeout: 5))")
        QA.shot("chips-1-desc")
        QA.dumpTree(app, "chips-desc-tree")
        if done.exists { done.tap() }
        scrollChips(app)
        QA.shot("chips-2-scrolled")
        QA.dumpTree(app, "chips-scrolled-tree")
        QA.element("watch.shareButton", in: app).tap()
        QA.shot("chips-3-share")
        QA.dumpTree(app, "chips-share-tree")
        if app.buttons["Close"].firstMatch.exists { app.buttons["Close"].firstMatch.tap() } else { QA.log("no share Close; sheet tree above") ; app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap() }
        let more = QA.element("player.moreButton", in: app)
        QA.log("moreButton hittable=\(more.isHittable)")
        more.tap()
        QA.shot("chips-4-more")
        QA.dumpTree(app, "chips-more-tree")
    }

    func testOptions() {
        let app = openVideo("dQw4w9WgXcQ")
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 20)
        scrollChips(app)
        let more = QA.element("player.moreButton", in: app)
        more.tap()
        QA.shot("opt-1")
        QA.dumpTree(app, "opt-1-tree")
        let items = app.descendants(matching: .any).matching(NSPredicate(format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.menuItem.rawValue, XCUIElement.ElementType.button.rawValue))
        for i in 0..<min(items.count, 60) { let e = items.element(boundBy: i); if e.frame.minY > 300 { QA.log("item \(e.elementType.rawValue) '\(e.label)' id=\(e.identifier) y=\(e.frame.minY)") } }
    }

    func openMore(_ app: XCUIApplication) {
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 20)
        scrollChips(app)
        QA.element("player.moreButton", in: app).tap()
    }
    func listMenu(_ app: XCUIApplication, _ tag: String) {
        let items = app.buttons.allElementsBoundByIndex.filter { $0.frame.minY > 300 && $0.frame.minY < 800 && $0.frame.minX > 100 }
        for e in items { QA.log("\(tag): '\(e.label)' id=\(e.identifier) sel=\(e.isSelected) val=\(e.value ?? "")") }
    }

    func testSubmenus() {
        let app = openVideo("dQw4w9WgXcQ")
        openMore(app)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Speed' AND identifier != 'player.moreButton'")).firstMatch.tap(); QA.shot("sub-speed"); listMenu(app, "speed")
        // back via tap outside
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.7)).tap()
        QA.element("player.moreButton", in: app).tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Quality'")).firstMatch.tap(); QA.shot("sub-quality"); listMenu(app, "quality")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.7)).tap()
        QA.element("player.moreButton", in: app).tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sleep timer'")).firstMatch.tap(); QA.shot("sub-sleep"); listMenu(app, "sleep")
    }

    func cur(_ app: XCUIApplication) -> String { QA.element("player.currentTimeLabel", in: app).label }

    func testGesturesMini() {
        let app = openVideo("dQw4w9WgXcQ")
        _ = QA.element("watch.page", in: app).waitForExistence(timeout: 20)
        showControls(app)
        let t0 = cur(app); QA.log("t0=\(t0)")
        // wait controls hide
        let play = QA.element("player.playPauseButton", in: app)
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: play)], timeout: 10)
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.12))
        right.doubleTap()
        QA.shot("gm-1-dbl-right")
        showControls(app); let t1 = cur(app); QA.log("after dbl right t1=\(t1)")
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: play)], timeout: 10)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.12)).doubleTap()
        QA.shot("gm-2-dbl-left")
        showControls(app); QA.log("after dbl left t2=\(cur(app))")
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: play)], timeout: 10)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).doubleTap()
        QA.shot("gm-3-dbl-mid")
        // swipe down to minimize
        let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
        let b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        a.press(forDuration: 0.1, thenDragTo: b)
        let mini = QA.element("miniPlayer.bar", in: app)
        QA.log("mini appears=\(mini.waitForExistence(timeout: 5)) frame=\(mini.frame)")
        QA.shot("gm-4-mini")
        QA.dumpTree(app, "gm-mini-tree")
        // drag mini to other corner
        mini.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.2)))
        QA.shot("gm-5-mini-dragged")
        QA.log("mini frame after drag=\(mini.frame)")
        // pinch
        mini.pinch(withScale: 2.0, velocity: 2)
        QA.shot("gm-6-mini-pinched")
        QA.log("mini frame after pinch=\(mini.frame)")
        // tab switching while minimized
        QA.tapTab("account", in: app); QA.shot("gm-7-mini-account")
        QA.log("mini on account tab exists=\(mini.exists) frame=\(mini.frame)")
        QA.tapTab("search", in: app); QA.shot("gm-8-mini-search")
        // restore
        mini.tap()
        QA.log("restored watch.page=\(QA.element("watch.page", in: app).waitForExistence(timeout: 5))")
        QA.shot("gm-9-restored")
    }

    func testRotate() {
        let app = openVideo("dQw4w9WgXcQ", slow: false)
        _ = QA.element("watch.page", in: app).waitForExistence(timeout: 20)
        showControls(app)
        QA.tap("player.landscapeLockButton", in: app)
        QA.shot("rot-1-fs-button")
        QA.log("orientation=\(XCUIDevice.shared.orientation.rawValue)")
        QA.dumpTree(app, "rot-1-tree")
        showControls(app)
        QA.shot("rot-2-controls")
        let exit = QA.element("player.landscapeLockButton", in: app)
        QA.log("exit label=\(exit.label)")
        exit.tap()
        QA.shot("rot-3-back")
        // physical rotation
        XCUIDevice.shared.orientation = .landscapeLeft
        QA.shot("rot-4-rotated")
        QA.dumpTree(app, "rot-4-tree")
        XCUIDevice.shared.orientation = .portrait
        QA.shot("rot-5-portrait")
        QA.log("watch.page exists after rotate back=\(QA.element("watch.page", in: app).exists)")
    }

    func testPhysicalRotate() {
        let app = openVideo("dQw4w9WgXcQ", slow: false)
        _ = QA.element("watch.page", in: app).waitForExistence(timeout: 20)
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 15)
        XCUIDevice.shared.orientation = .landscapeLeft
        let w = app.windows.firstMatch
        let ok = QA.wait(w, "frame.size.width > frame.size.height", timeout: 8)
        QA.log("window landscape=\(ok) frame=\(w.frame)")
        QA.shot("prot-1-landscape")
        QA.dumpTree(app, "prot-1-tree")
        QA.log("upNext exists in landscape=\(QA.element("watch.upNext", in: app).isHittable)")
        XCUIDevice.shared.orientation = .portrait
        let ok2 = QA.wait(w, "frame.size.width < frame.size.height", timeout: 8)
        QA.log("window portrait=\(ok2) frame=\(w.frame)")
        QA.shot("prot-2-portrait")
        QA.log("watch.page=\(QA.element("watch.page", in: app).exists) upNext=\(QA.element("watch.upNext", in: app).exists)")
    }

    func testAutoplay() {
        let app = openVideo("jNQXAC9IVRw")
        let t = QA.secondsUntilExists(QA.element("watch.page", in: app), timeout: 20)
        QA.log("watch.page \(t)s")
        showControls(app)
        QA.shot("ap-1")
        QA.log("duration=\(QA.element("player.durationLabel", in: app).label)")
        let bar = QA.element("player.progressBar", in: app)
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        QA.shot("ap-2-seeked")
        let cd = QA.element("player.autoplayCountdown", in: app)
        let tc = QA.secondsUntilExists(cd, timeout: 25)
        QA.log("countdown after \(tc)s")
        QA.shot("ap-3-countdown")
        QA.dumpTree(app, "ap-countdown-tree")
        if tc >= 0 {
            let cancel = app.buttons["Cancel"].firstMatch
            if cancel.exists { cancel.tap(); QA.shot("ap-4-cancelled"); QA.log("countdown gone=\(!cd.exists)") }
        }
    }

    func testSettings() {
        let app = QA.launch(["--uitesting-tab=account"], signOut: true)
        QA.tap("account.settingsButton", in: app)
        sleepOK(app)
        QA.shot("set-1")
        QA.dumpTree(app, "set-1-tree")
        app.swipeUp(); QA.shot("set-2")
        app.swipeUp(); QA.shot("set-3")
        app.swipeUp(); QA.shot("set-4")
        QA.dumpTree(app, "set-4-tree")
    }
    func sleepOK(_ app: XCUIApplication) { _ = app.navigationBars["Settings"].waitForExistence(timeout: 5) }

    func testSettingsToggles() {
        let app = QA.launch(["--uitesting-tab=account", "--uitesting-reset-settings"], signOut: true)
        QA.tap("account.settingsButton", in: app)
        sleepOK(app)
        for sw in app.switches.allElementsBoundByIndex { QA.log("switch '\(sw.label)' = \(sw.value ?? "") id=\(sw.identifier)") }
        // flip each visible switch twice
        for name in ["Autoplay next video", "Background play", "Picture in Picture", "Save watch history"] {
            let sw = app.switches[name]
            guard sw.exists else { QA.log("MISSING switch \(name)"); continue }
            let v0 = sw.value as? String ?? ""
            flip(sw); let v1 = sw.value as? String ?? ""
            flip(sw); let v2 = sw.value as? String ?? ""
            QA.log("toggle \(name): \(v0) -> \(v1) -> \(v2)")
        }
        // Autoplay delay picker hidden when autoplay off?
        flip(app.switches["Autoplay next video"])
        QA.log("delay picker with autoplay off exists=\(QA.element("settings.autoplayDelayPicker", in: app).exists)")
        QA.shot("st-autoplay-off")
        flip(app.switches["Autoplay next video"])
        // Wi-Fi quality picker
        QA.tap("settings.qualityPicker", in: app)
        QA.shot("st-wifi-picker")
        QA.dumpTree(app, "st-wifi-tree")
        let opts = app.buttons.allElementsBoundByIndex.filter { $0.frame.minY > 100 }.map { $0.label }
        QA.log("wifi options: \(opts)")
        if app.buttons["720p"].exists { app.buttons["720p"].tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap() }
        QA.shot("st-wifi-after")
        QA.log("wifi value now=\(QA.element("settings.qualityPicker", in: app).value ?? "")")
        QA.tap("settings.cellularQualityPicker", in: app)
        QA.shot("st-cell-picker")
        let o2 = app.buttons.allElementsBoundByIndex.filter { $0.frame.minY > 100 }.map { $0.label }
        QA.log("cell options: \(o2)")
        if app.buttons["360p"].exists { app.buttons["360p"].tap() }
        QA.log("cell value now=\(QA.element("settings.cellularQualityPicker", in: app).value ?? "")")
        // diagnostics
        app.swipeUp(); app.swipeUp(); app.swipeUp()
        QA.tap("settings.diagnosticsLink", in: app)
        QA.shot("st-diag-1")
        QA.dumpTree(app, "st-diag-tree")
        if app.buttons["Refresh client config"].exists {
            app.buttons["Refresh client config"].tap()
            QA.shot("st-diag-2-refreshing")
            _ = app.staticTexts["Refreshing…"].waitForNonExistence(timeout: 15)
            QA.shot("st-diag-3-done")
        }
    }

    func flip(_ sw: XCUIElement) {
        sw.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        usleep(400_000)
    }

    func secs(_ l: String) -> Int { let p = l.split(separator: ":").compactMap { Int($0) }; return p.count == 2 ? p[0]*60+p[1] : (p.count == 3 ? p[0]*3600+p[1]*60+p[2] : -1) }
    func testBackground() {
        let app = openVideo("dQw4w9WgXcQ")
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 20)
        showControls(app)
        let a = secs(cur(app)); QA.log("t before home=\(a) (\(Date()))")
        XCUIDevice.shared.press(.home)
        _ = XCTWaiter().wait(for: [XCTestExpectation(description: "bg")], timeout: 12)
        QA.log("home pressed at \(Date())")
        app.activate()
        _ = QA.element("watch.page", in: app).waitForExistence(timeout: 8)
        showControls(app)
        let b = secs(cur(app)); QA.log("t after return=\(b) delta=\(b - a) (expected ~12+ if background audio continued) \(Date())")
        QA.shot("bgnd-1")
    }

    func testBgOff() {
        var app = QA.launch(["--uitesting-tab=account"], signOut: true)
        QA.tap("account.settingsButton", in: app)
        sleepOK(app)
        flip(app.switches["Background play"])
        QA.log("bg play now=\(app.switches["Background play"].value ?? "")")
        app.terminate()
        app = openVideo("dQw4w9WgXcQ")
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 20)
        showControls(app)
        let a = secs(cur(app)); let w0 = Date()
        XCUIDevice.shared.press(.home)
        _ = XCTWaiter().wait(for: [XCTestExpectation(description: "bg")], timeout: 12)
        app.activate()
        _ = QA.element("watch.page", in: app).waitForExistence(timeout: 8)
        showControls(app)
        let b = secs(cur(app))
        QA.log("bg OFF: t before=\(a) after=\(b) delta=\(b-a) wall=\(Date().timeIntervalSince(w0))")
        // restore
        app.terminate()
        app = QA.launch(["--uitesting-tab=account"], signOut: true)
        QA.tap("account.settingsButton", in: app)
        sleepOK(app)
        flip(app.switches["Background play"])
        QA.log("bg play restored=\(app.switches["Background play"].value ?? "")")
    }

    func testCardTap() {
        let app = QA.launch(["--uitesting-reset-settings"], signOut: true)
        guard let card = QA.firstVideoCard(in: app) else { QA.log("NO CARD"); return }
        QA.log("card id=\(card.identifier)")
        for i in 0..<3 {
            let cards = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.' AND label CONTAINS ','"))
            let c = cards.element(boundBy: i)
            let t0 = Date()
            c.tap()
            let page = QA.element("watch.page", in: app)
            let tPage = QA.secondsUntilExists(page, timeout: 20)
            // first frame proxy: controls tappable & time label advancing
            let tap0 = Date()
            let play = QA.element("player.playPauseButton", in: app)
            var tCtl = -1.0
            for _ in 0..<40 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
                if play.waitForExistence(timeout: 0.5) { tCtl = Date().timeIntervalSince(t0); break }
            }
            _ = tap0
            // time advancing
            let lbl = QA.element("player.currentTimeLabel", in: app)
            let s0 = lbl.label
            let adv = QA.wait(lbl, "label != '\(s0)'", timeout: 15)
            let tAdv = Date().timeIntervalSince(t0)
            QA.log("PERF card\(i): watch.page=\(tPage)s controls=\(tCtl)s timeAdvanced=\(adv) at \(tAdv)s (from \(s0))")
            QA.shot("card-\(i)")
            // close
            let back = QA.element("player.backButton", in: app)
            if back.exists { back.tap() }
            let mini = QA.element("miniPlayer.bar", in: app)
            _ = mini.waitForExistence(timeout: 4)
            // swipe mini away to stop
            mini.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 1.2, dy: 0.8)))
            QA.log("mini after fling exists=\(mini.waitForNonExistence(timeout: 3) ? "gone" : "still")")
        }
    }

    func testSlowFlow() {
        let app = QA.launch([], slow: true, signOut: true)
        guard let card = QA.firstVideoCard(in: app) else { QA.log("NO CARD"); return }
        QA.shot("slow-0-before")
        card.tap()
        QA.log("page=\(QA.element("watch.page", in: app).waitForExistence(timeout: 20)) upNext=\(QA.element("watch.upNext", in: app).waitForExistence(timeout: 20))")
        QA.shot("slow-1-after-tap")
        QA.log("MARK opened")
        showControls(app)
        QA.element("player.backButton", in: app).tap()
        let mini = QA.element("miniPlayer.bar", in: app)
        _ = mini.waitForExistence(timeout: 6)
        QA.log("MARK minimized")
        _ = XCTWaiter().wait(for: [XCTestExpectation(description: "settle")], timeout: 3)
        mini.tap()
        _ = QA.element("watch.page", in: app).waitForExistence(timeout: 6)
        QA.log("MARK restored")
        _ = XCTWaiter().wait(for: [XCTestExpectation(description: "settle")], timeout: 3)
        XCUIDevice.shared.orientation = .landscapeLeft
        QA.log("MARK rotated")
        _ = XCTWaiter().wait(for: [XCTestExpectation(description: "settle")], timeout: 5)
        XCUIDevice.shared.orientation = .portrait
        QA.log("MARK rotated back")
        _ = XCTWaiter().wait(for: [XCTestExpectation(description: "settle")], timeout: 5)
    }

    func testMiniBehaviors() {
        let app = openVideo("dQw4w9WgXcQ")
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 20)
        let title0 = QA.element("player.titleLabel", in: app).label
        // minimize via back
        showControls(app); QA.element("player.backButton", in: app).tap()
        let mini = QA.element("miniPlayer.bar", in: app)
        QA.log("mini=\(mini.waitForExistence(timeout: 5)) label=\(mini.label)")
        // play another video while minimized: tap first feed card
        guard let card = QA.firstVideoCard(in: app) else { QA.log("NO CARD"); return }
        let cid = card.identifier
        card.tap()
        QA.log("card tapped \(cid); watch.page=\(QA.element("watch.page", in: app).waitForExistence(timeout: 10)) miniStillThere=\(mini.exists)")
        QA.shot("mb-1-other-video")
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 15)
        QA.log("title now=\(QA.element("player.titleLabel", in: app).label) (was \(title0))")
        // minimize again then fling away
        showControls(app); QA.element("player.backButton", in: app).tap()
        _ = mini.waitForExistence(timeout: 5)
        QA.shot("mb-2-mini2")
        let f = mini.frame
        QA.log("mini frame \(f)")
        mini.swipeRight()
        QA.log("after swipeRight mini gone=\(mini.waitForNonExistence(timeout: 4))")
        QA.shot("mb-3-after-swipe")
        if mini.exists {
            let st = mini.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            st.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 1.0, dy: 0.7)), withVelocity: 3000, thenHoldForDuration: 0)
            QA.log("after fling mini gone=\(mini.waitForNonExistence(timeout: 4))")
            QA.shot("mb-4-after-fling")
        }
        // swipe down on player to minimize
        card.tap()
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 15)
        let page = QA.element("watch.page", in: app)
        page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)), withVelocity: 1500, thenHoldForDuration: 0)
        QA.log("swipe-down mini appears=\(mini.waitForExistence(timeout: 5))")
        // Up next while minimized? tab switch then restore
        QA.tapTab("popular", in: app); QA.tapTab("subscriptions", in: app); QA.tapTab("search", in: app)
        QA.shot("mb-5-tabs")
        QA.log("mini after tab hops exists=\(mini.exists)")
        QA.tapTab("account", in: app)
        QA.tap("account.settingsButton", in: app)
        QA.shot("mb-6-settings-with-mini")
        QA.log("mini on settings exists=\(mini.exists)")
    }

    func testChannelsLocal() {
        let app = QA.launch(["--uitesting-tab=account"], signOut: true)
        QA.tap("account.channels", in: app)
        QA.shot("ch-1")
        QA.dumpTree(app, "ch-tree")
    }
    func testVideosMisc() {
        // long video, music video, live
        for (name, id) in [("long", "dQw4w9WgXcQ"), ("music", "kJQP7kiw5Fk"), ("live", "jfKfPfyJRdk")] {
            let app = openVideo(id)
            let t0 = Date()
            let ok = QA.element("watch.page", in: app).waitForExistence(timeout: 20)
            _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 15)
            showControls(app)
            QA.log("\(name) \(id): page=\(ok) tUpNext=\(Date().timeIntervalSince(t0))")
            QA.log("\(name) live=\(QA.element("player.liveButton", in: app).exists) dur=\(QA.element("player.durationLabel", in: app).label) tos=\(QA.element("tosPlayer.stateLabel", in: app).exists) err=\(QA.element("player.errorBanner", in: app).exists)")
            QA.shot("misc-\(name)")
            QA.dumpTree(app, "misc-\(name)-tree")
            app.terminate()
        }
    }

    func testLive() {
        let app = openVideo("H3xY5MUYE9M")
        _ = QA.element("watch.page", in: app).waitForExistence(timeout: 20)
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 20)
        showControls(app)
        let lb = QA.element("player.liveButton", in: app)
        QA.log("liveButton=\(lb.exists) err=\(QA.element("player.errorBanner", in: app).exists)")
        QA.shot("live-1")
        QA.dumpTree(app, "live-tree")
        if lb.exists { QA.log("live label=\(lb.label)"); lb.tap(); QA.shot("live-2-after-goLive") }
    }

    func testCaptionsSleepAudioOnly() {
        let app = openVideo("dQw4w9WgXcQ")
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 20)
        scrollChips(app)
        QA.element("player.captionsMenu", in: app).tap()
        QA.shot("cap-1")
        let labels = app.buttons.allElementsBoundByIndex.filter { $0.frame.minY > 250 && $0.frame.minY < 900 && $0.frame.minX > 80 }.map { $0.label }
        QA.log("caption options: \(labels)")
        if let en = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'English'")).firstMatch as XCUIElement?, en.exists { en.tap(); QA.log("picked English") }
        else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.75)).tap() }
        showControls(app)
        QA.shot("cap-2-on")
        // sleep timer
        QA.element("player.moreButton", in: app).tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sleep timer'")).firstMatch.tap()
        QA.shot("sleep-1")
        let opts = app.buttons.allElementsBoundByIndex.filter { $0.frame.minY > 250 && $0.frame.minY < 800 && $0.frame.minX > 80 }.map { $0.label }
        QA.log("sleep options: \(opts)")
        app.buttons["30 min"].firstMatch.tap()
        QA.element("player.moreButton", in: app).tap()
        let st = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sleep timer'")).firstMatch
        QA.log("sleep row now: \(st.label)")
        QA.shot("sleep-2")
        // audio only
        app.buttons["Audio only"].firstMatch.tap()
        QA.shot("audioonly-1")
        QA.log("audioOnlyOverlay=\(QA.element("player.audioOnlyOverlay", in: app).waitForExistence(timeout: 5))")
    }
}
