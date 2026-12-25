import XCTest

/// fixer-final: QA-073, 075, 077, 078, 079, 080, 081, 082. Run once on the old build
/// with `QA_PHASE=before`-style out dirs, once on the fix; shots are named per row.
final class FixerFinalDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func settle(_ s: TimeInterval) { _ = XCTWaiter().wait(for: [XCTestExpectation()], timeout: s) }

    func search(_ app: XCUIApplication, _ q: String) {
        QA.tapTab("search", in: app)
        let f = QA.element("search.field", in: app)
        XCTAssertTrue(f.waitForExistence(timeout: 10))
        QA.type(q + "\n", into: f, in: app)
    }

    func applyType(_ app: XCUIApplication, _ label: String) {
        QA.tap("search.filterButton", in: app)
        let g = app.buttons["Sheet Grabber"].firstMatch
        if g.waitForExistence(timeout: 5) {
            g.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)))
        }
        let b = app.buttons[label].firstMatch
        for _ in 0..<4 where !(b.exists && b.isHittable) { app.swipeUp() }
        guard b.exists else {
            QA.log("type option missing: \(label)")
            QA.dumpTree(app, "type-\(label)")
            return
        }
        b.tap()
        let ap = app.buttons["Apply"].firstMatch
        if !ap.isHittable { app.swipeDown() }
        ap.tap()
        _ = app.buttons["Apply"].waitForNonExistence(timeout: 5)
    }

    // QA-073: Type > Channel → channel rows → channel page; Playlist → playlist rows → playlist page; no Movie.
    func testSearchTypes() {
        let app = QA.launch(["--uitesting-tab=search"])
        search(app, "swift tutorial")
        _ = QA.firstVideoCard(in: app)
        applyType(app, "Channel")
        let ch = app.buttons.matching(identifier: "search.channelRow").firstMatch
        QA.log(
            "channel rows: \(ch.waitForExistence(timeout: 15)) count \(app.buttons.matching(identifier: "search.channelRow").count)"
        )
        QA.shot("073-channel-results")
        QA.dumpTree(app, "073-channel-results")
        if ch.exists {
            let name = ch.label
            ch.tap()
            let header = QA.element("channel.header", in: app)
            QA.log("channel page for '\(name)': \(header.waitForExistence(timeout: 15))")
            settle(2)
            QA.shot("073-channel-page")
            app.buttons["BackButton"].firstMatch.tap()
        }
        applyType(app, "Playlist")
        let pl = app.buttons.matching(identifier: "search.playlistRow").firstMatch
        QA.log(
            "playlist rows: \(pl.waitForExistence(timeout: 15)) count \(app.buttons.matching(identifier: "search.playlistRow").count)"
        )
        QA.shot("073-playlist-results")
        QA.dumpTree(app, "073-playlist-results")
        if pl.exists {
            pl.tap()
            let header = QA.element("playlist.header", in: app)
            QA.log("playlist page: \(header.waitForExistence(timeout: 15))")
            settle(2)
            QA.shot("073-playlist-page")
            app.buttons["BackButton"].firstMatch.tap()
        }
        QA.tap("search.filterButton", in: app)
        settle(1)
        app.swipeUp()
        QA.log("Movie option present: \(app.buttons["Movie"].exists)")
        QA.shot("073-type-options")
    }

    // QA-075 + QA-077: Featured card menu has Go to channel; Favorite / Unfavorite toast.
    func testFeaturedMenuAndFavorite() {
        let app = QA.launch(["--uitesting-tab=featured"])
        guard QA.firstVideoCard(in: app) != nil else {
            QA.log("NO CARD")
            return
        }
        settle(2)
        let more = app.buttons.matching(NSPredicate(format: "label == 'More actions'"))
        let n = more.count
        var withChannel = 0
        for i in 0..<min(n, 5) {
            more.element(boundBy: i).tap()
            if app.buttons["Go to channel"].waitForExistence(timeout: 3) { withChannel += 1 }
            if i == 0 { QA.shot("075-menu-first") }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.95)).tap()
            settle(0.6)
        }
        QA.log("featured menus with Go to channel: \(withChannel)/\(min(n, 5))")
        QA.dumpTree(app, "075-featured")
        // Favorite toast
        more.element(boundBy: 0).tap()
        let fav = app.buttons["Favorite"].firstMatch
        let unfav = app.buttons["Unfavorite"].firstMatch
        let label = fav.waitForExistence(timeout: 3) ? "Favorite" : "Unfavorite"
        app.buttons[label].firstMatch.tap()
        QA.shot("077-toast-immediate")
        let toast = app.descendants(matching: .any).matching(identifier: "player.toast").firstMatch
        QA.log("after \(label): toast \(toast.waitForExistence(timeout: 3)) '\(toast.exists ? toast.label : "")'")
        QA.shot("077-toast-1")
        settle(3)
        more.element(boundBy: 0).tap()
        let otherLabel = label == "Favorite" ? "Unfavorite" : "Favorite"
        let other = label == "Favorite" ? unfav : fav
        if other.waitForExistence(timeout: 3) {
            other.tap()
            let t2 = app.descendants(matching: .any).matching(identifier: "player.toast").firstMatch
            QA.log("after \(otherLabel): toast \(t2.waitForExistence(timeout: 3)) '\(t2.exists ? t2.label : "")'")
            QA.shot("077-toast-2")
        }
    }

    // QA-075: Go to channel / avatar on a Home tile with no channel link resolves on tap.
    func testGoToChannel() {
        let app = QA.launch(["--uitesting-tab=featured"])
        guard QA.firstVideoCard(in: app) != nil else { QA.log("NO CARD"); return }
        app.buttons.matching(NSPredicate(format: "label == 'More actions'")).element(boundBy: 0).tap()
        let go = app.buttons["Go to channel"].firstMatch
        QA.log("menu Go to channel: \(go.waitForExistence(timeout: 3))")
        go.tap()
        QA.log("channel page: \(QA.element("channel.header", in: app).waitForExistence(timeout: 15))")
        settle(2)
        QA.shot("075-channel-page")
    }

    // QA-078: playlist with unavailable videos.
    func testUnavailablePlaylist() {
        let app = QA.launch(["--uitesting-tab=account"])
        _ = QA.tap("account.playlists", in: app)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Video Music'")).firstMatch
        guard row.waitForExistence(timeout: 15) else {
            QA.log("no Video Music playlist")
            QA.dumpTree(app, "078-playlists")
            return
        }
        row.tap()
        _ = QA.firstVideoCard(in: app)
        settle(3)
        QA.shot("078-playlist")
        QA.dumpTree(app, "078-playlist")
        let blank = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.' AND label == ''"))
            .count
        let cards = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'video.card.' AND label != 'More actions' AND label != ''")
        ).count
        QA.log("playlist titled cards \(cards), untitled \(blank)")
    }

    func openSettings(_ app: XCUIApplication) {
        QA.tapTab("account", in: app)
        _ = QA.tap("account.settingsButton", in: app)
        settle(1)
    }
    func scrollTo(_ el: XCUIElement, _ app: XCUIApplication) {
        for _ in 0..<8 where !(el.exists && el.isHittable) { app.swipeUp() }
    }

    // QA-079 (confirmation) + QA-080 (Edit on empty list).
    func testSettings() {
        let app = QA.launch(["--uitesting-tab=account"])
        openSettings(app)
        let clr = app.buttons["settings.clearLocalHistoryButton"].firstMatch
        scrollTo(clr, app)
        QA.shot("079-row")
        clr.tap()
        settle(1)
        QA.shot("079-confirm")
        let buttons = app.buttons.allElementsBoundByIndex.map(\.label).filter { $0.contains("Clear") || $0 == "Cancel" }
        QA.log("after tap: alerts \(app.alerts.count) sheets \(app.sheets.count) buttons \(buttons)")
        // A popover: tap outside to dismiss.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.15)).tap()
        settle(1)
        let ex = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Excluded channels'")).firstMatch
        scrollTo(ex, app)
        ex.tap()
        settle(1)
        QA.shot("080-excluded")
        QA.log("excluded: Edit button present \(app.buttons["Edit"].exists)")
    }

    // QA-081: captions chip state.
    func testCaptions() {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"])
        _ = QA.element("watch.upNext", in: app).waitForExistence(timeout: 25)
        QA.element("watch.commentsRow", in: app).swipeLeft()
        let cap = QA.element("player.captionsMenu", in: app)
        QA.log("chip exists \(cap.waitForExistence(timeout: 5)) selected \(cap.isSelected)")
        cap.tap()
        let en = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'English'")).firstMatch
        if en.waitForExistence(timeout: 5) { en.tap() } else { QA.log("no English track") }
        settle(2)
        QA.shot("081-on")
        QA.log("chip after on: selected \(cap.isSelected) label '\(cap.label)'")
        cap.tap()
        let off = app.buttons["Off"].firstMatch
        if off.waitForExistence(timeout: 5) { off.tap() }
        settle(2)
        QA.shot("081-off")
        QA.log("chip after off: selected \(cap.isSelected)")
    }

    // QA-082: landscape Featured + portrait reference.
    func testLandscape() {
        let app = QA.launch(["--uitesting-tab=featured"])
        _ = QA.firstVideoCard(in: app)
        settle(3)
        QA.shot("082-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        settle(2)
        QA.shot("082-landscape")
        let list = QA.element("featured.list", in: app)
        list.swipeUp()
        settle(1.5)
        QA.shot("082-landscape-scrolled")
        for _ in 0..<6 { list.swipeUp(velocity: .fast) }
        settle(2)
        QA.shot("082-landscape-deep")
        QA.dumpTree(app, "082-landscape")
        XCUIDevice.shared.orientation = .portrait
        settle(1.5)
    }
}
