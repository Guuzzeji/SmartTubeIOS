import XCTest

final class VerifierAccountDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    func channelNames(_ app: XCUIApplication) -> Set<String> {
        var names = Set<String>()
        var stale = 0
        for _ in 0..<40 where stale < 3 {
            let before = names.count
            for c in app.cells.allElementsBoundByIndex {
                let b = c.buttons.firstMatch
                if b.exists { names.insert(b.label) }
            }
            stale = names.count == before ? stale + 1 : 0
            app.swipeUp()
        }
        return names
    }

    func openChannels(_ app: XCUIApplication) {
        QA.tapTab("account", in: app)
        QA.tap("account.channels", in: app, timeout: 15)
        _ = app.cells.firstMatch.waitForExistence(timeout: 30)
    }

    func testChannelsBaseline() {
        let app = QA.launch(["--uitesting-tab=account"])
        XCTAssertTrue(QA.element("account.header", in: app).waitForExistence(timeout: 20))
        openChannels(app)
        QA.shot("a1-channels-top")
        QA.dumpTree(app, "a1-channels")
        let n = channelNames(app)
        QA.log("channels(\(n.count)) hasRick=\(n.contains("Rick Astley")) sample=\(n.sorted().prefix(15))")
        QA.shot("a2-channels-end")
    }

    /// Subscribe/unsubscribe from watch page via deeplink. mode: expects to end in the given state.
    func toggleWatch(video: String, wantSubscribed: Bool) {
        let app = QA.launch(["--uitesting-deeplink-video=\(video)"])
        let sub = QA.element("watch.subscribeButton", in: app)
        XCTAssertTrue(sub.waitForExistence(timeout: 30))
        _ = QA.wait(sub, "isEnabled == true", timeout: 20)
        let was = sub.label.contains("Subscribed")
        QA.log("watch \(video) sub before='\(sub.label)'")
        if was != wantSubscribed {
            sub.tap()
            if was { let un = app.buttons["Unsubscribe"].firstMatch; if un.waitForExistence(timeout: 5) { un.tap() } }
            _ = QA.wait(sub, wantSubscribed ? "label CONTAINS 'Subscribed'" : "NOT label CONTAINS 'Subscribed'", timeout: 15)
        }
        QA.log("watch sub after='\(sub.label)'")
        QA.shot("b-watch-\(wantSubscribed)")
    }

    func testSubscribeRick() { toggleWatch(video: "dQw4w9WgXcQ", wantSubscribed: true) }

    func testChannelsHasRick() {
        let app = QA.launch(["--uitesting-tab=account"])
        XCTAssertTrue(QA.element("account.header", in: app).waitForExistence(timeout: 20))
        openChannels(app)
        let n = channelNames(app)
        QA.log("channels(\(n.count)) hasRick=\(n.contains("Rick Astley"))")
    }

    /// From the open Channels list, go to Rick's channel page via the row, unsubscribe, go back.
    func testUnsubscribeFromChannelPage() {
        let app = QA.launch(["--uitesting-tab=account"])
        XCTAssertTrue(QA.element("account.header", in: app).waitForExistence(timeout: 20))
        openChannels(app)
        let rick = app.cells.buttons.matching(NSPredicate(format: "label == 'Rick Astley'")).firstMatch
        for _ in 0..<40 where !(rick.exists && rick.isHittable) { app.swipeUp() }
        XCTAssertTrue(rick.exists, "rick row")
        rick.tap()
        let follow = QA.element("channel.followButton", in: app)
        XCTAssertTrue(follow.waitForExistence(timeout: 20))
        _ = QA.wait(follow, "isEnabled == true", timeout: 15)
        QA.log("follow label before='\(follow.label)'")
        follow.tap()
        let un = app.buttons["Unsubscribe"].firstMatch
        if un.waitForExistence(timeout: 5) { un.tap() }
        _ = QA.wait(follow, "NOT label CONTAINS 'Subscribed'", timeout: 15)
        QA.log("follow label after='\(follow.label)'")
        QA.shot("c1-unsub")
        app.navigationBars.buttons.firstMatch.tap()
        _ = app.cells.firstMatch.waitForExistence(timeout: 10)
        QA.shot("c2-back-in-list")
        let n = channelNames(app)
        QA.log("after unsub (no refresh) channels(\(n.count)) hasRick=\(n.contains("Rick Astley"))")
    }

    // MARK: QA-060 like trait
    func testLikeTrait() {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"])
        XCTAssertTrue(QA.element("watch.subscribeButton", in: app).waitForExistence(timeout: 30))
        func chip(_ l: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", l)).firstMatch
        }
        for _ in 0..<3 where !chip("Like").isHittable { app.buttons["Comments"].firstMatch.swipeLeft() }
        func state(_ tag: String) {
            QA.log("\(tag): Like selected=\(chip("Like").isSelected) Dislike selected=\(chip("Dislike").isSelected) labels='\(chip("Like").label)'/'\(chip("Dislike").label)'")
        }
        state("initial")
        let wasLiked = chip("Like").isSelected
        chip("Like").tap(); _ = QA.wait(chip("Like"), wasLiked ? "isSelected == false" : "isSelected == true", timeout: 10)
        state("after Like tap"); QA.shot("l1-liked")
        QA.dumpTree(app, "l1-liked")
        chip("Like").tap(); _ = QA.wait(chip("Like"), wasLiked ? "isSelected == true" : "isSelected == false", timeout: 10)
        state("after Like tap again")
        chip("Dislike").tap(); _ = QA.wait(chip("Dislike"), "isSelected == true", timeout: 10)
        state("after Dislike tap"); QA.shot("l2-disliked")
        chip("Dislike").tap(); _ = QA.wait(chip("Dislike"), "isSelected == false", timeout: 10)
        state("after Dislike again")
        if wasLiked { chip("Like").tap(); _ = QA.wait(chip("Like"), "isSelected == true", timeout: 10); state("restored") }
    }

    func testLikeOnly() {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"])
        XCTAssertTrue(QA.element("watch.subscribeButton", in: app).waitForExistence(timeout: 30))
        let like = app.buttons.matching(NSPredicate(format: "label == 'Like'")).firstMatch
        for _ in 0..<3 where !like.isHittable { app.buttons["Comments"].firstMatch.swipeLeft() }
        QA.log("before selected=\(like.isSelected) hittable=\(like.isHittable)")
        like.tap()
        let ok = QA.wait(like, "isSelected == true", timeout: 25)
        QA.log("after first tap selected=\(like.isSelected) waitOK=\(ok)")
        QA.shot("lo-1"); QA.dumpTree(app, "lo-1")
        like.tap()
        let ok2 = QA.wait(like, "isSelected == false", timeout: 25)
        QA.log("after second tap selected=\(like.isSelected) waitOK=\(ok2)")
        QA.shot("lo-2")
    }

    // MARK: QA-056 playlists
    func testAccountPlaylists() {
        let app = QA.launch(["--uitesting-tab=account"])
        XCTAssertTrue(QA.element("account.header", in: app).waitForExistence(timeout: 20))
        QA.tap("account.playlists", in: app, timeout: 15)
        _ = app.cells.firstMatch.waitForExistence(timeout: 30)
        _ = app.images.firstMatch.waitForExistence(timeout: 10)
        QA.shot("p1-playlists")
        QA.dumpTree(app, "p1-playlists")
        for c in app.cells.allElementsBoundByIndex.prefix(12) { QA.log("cell: \(c.label) | \(c.staticTexts.allElementsBoundByIndex.map(\.label))") }
    }

    // MARK: QA-057 save sheet + pick
    func testSaveSheetPick() {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"])
        let save = QA.element("watch.playlistButton", in: app)
        XCTAssertTrue(save.waitForExistence(timeout: 30))
        let like0 = app.buttons.matching(NSPredicate(format: "label == 'Like'")).firstMatch
        let y = like0.frame.midY / app.frame.height
        for _ in 0..<3 { app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: y)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: y))) }
        save.tap()
        XCTAssertTrue(app.navigationBars["Save to playlist"].waitForExistence(timeout: 15), "title")
        _ = app.cells.firstMatch.waitForExistence(timeout: 20)
        QA.log("Liked videos listed=\(app.buttons["Liked videos"].exists || app.staticTexts["Liked videos"].exists)")
        QA.shot("s1-sheet"); QA.dumpTree(app, "s1-sheet")
        for c in app.cells.allElementsBoundByIndex.prefix(10) { QA.log("row: \(c.label)") }
        let row = app.cells.element(boundBy: 1).exists ? app.cells.element(boundBy: 1) : app.cells.firstMatch
        QA.log("picking '\(row.label)'")
        row.tap()
        let toast = QA.element("player.toast", in: app)
        QA.log("toast appeared=\(toast.waitForExistence(timeout: 10)) label='\(toast.label)'")
        QA.shot("s2-after-pick")
        QA.dumpTree(app, "s2-after-pick")
    }

    // MARK: QA-022 watch later round trip from card menu
    func testWatchLaterRoundTrip() {
        let app = QA.launch(["--uitesting-tab=featured"])
        guard let first = QA.firstVideoCard(in: app) else { return XCTFail("no card") }
        let cards = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.'"))
        let ids = Set(cards.allElementsBoundByIndex.map(\.identifier)).sorted()
        QA.log("card ids \(ids.prefix(5)) first=\(first.identifier)")
        let id = ids.first { $0 != "video.card.7TwGKheGpbc" } ?? ids[0]
        func more() -> XCUIElement { app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == 'More actions'", id)).firstMatch }
        XCTAssertTrue(more().waitForExistence(timeout: 10), "more")
        more().tap()
        QA.shot("w1-menu"); QA.dumpTree(app, "w1-menu")
        let save = app.buttons["Save to Watch later"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5), "save item")
        save.tap()
        let t1 = QA.element("player.toast", in: app)
        QA.log("toast1 exists=\(t1.waitForExistence(timeout: 10)) label='\(t1.label)'")
        QA.shot("w2-saved")
        _ = QA.wait(t1, "exists == false", timeout: 10)
        more().tap()
        QA.shot("w3-menu2"); QA.dumpTree(app, "w3-menu2")
        let rm = app.buttons["Remove from Watch later"].firstMatch
        QA.log("remove item exists=\(rm.waitForExistence(timeout: 5))")
        if rm.exists { rm.tap() }
        let t2 = QA.element("player.toast", in: app)
        QA.log("toast2 exists=\(t2.waitForExistence(timeout: 10)) label='\(t2.label)'")
        QA.shot("w4-removed")
    }

    func testWatchLaterList() {
        let app = QA.launch(["--uitesting-tab=account"])
        XCTAssertTrue(QA.element("account.header", in: app).waitForExistence(timeout: 20))
        QA.tap("account.watchLater", in: app, timeout: 15)
        _ = app.cells.firstMatch.waitForExistence(timeout: 20)
        QA.shot("wl-list")
        QA.log("watchLater cards=\(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.'")).count)")
    }

    /// Remove the first N Watch later rows via their own card menu (row token path) to restore state.
    func testWatchLaterRemoveTop() {
        let app = QA.launch(["--uitesting-tab=account"])
        XCTAssertTrue(QA.element("account.header", in: app).waitForExistence(timeout: 20))
        QA.tap("account.watchLater", in: app, timeout: 15)
        guard let first = QA.firstVideoCard(in: app, timeout: 30) else { return XCTFail("empty list") }
        let cards = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.'"))
        QA.log("WL top ids=\(cards.allElementsBoundByIndex.prefix(6).map(\.identifier)) first=\(first.identifier)")
        QA.shot("wr-0")
        for i in 0..<2 {
            let id = (cards.allElementsBoundByIndex.map(\.identifier).first { $0 == "video.card.gvzRPEW5eEc" || $0 == "video.card.7TwGKheGpbc" }) ?? ""
            if id.isEmpty { break }
            let more = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == 'More actions'", id)).firstMatch
            more.tap()
            let rm = app.buttons["Remove from Watch later"].firstMatch
            QA.log("round \(i) \(id) remove item=\(rm.waitForExistence(timeout: 5))")
            QA.shot("wr-menu-\(i)")
            if rm.exists { rm.tap() } else { break }
            let t = QA.element("player.toast", in: app)
            QA.log("toast='\(t.waitForExistence(timeout: 8) ? t.label : "none")'")
            _ = QA.wait(QA.element(id, in: app), "exists == false", timeout: 8)
            QA.log("row gone=\(!QA.element(id, in: app).exists)")
            QA.shot("wr-after-\(i)")
        }
    }

    func testUpcoming() {
        let app = QA.launch(["--uitesting-tab=subscriptions"])
        _ = QA.firstVideoCard(in: app, timeout: 40)
        var seen = Set<String>()
        for _ in 0..<25 {
            for e in app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'upcoming' OR label CONTAINS[c] 'scheduled' OR label CONTAINS[c] 'waiting'")).allElementsBoundByIndex {
                if seen.insert(e.label).inserted { QA.log("UPCOMING-ish: \(e.label) [\(e.elementType.rawValue)]"); QA.shot("up-\(seen.count)") }
            }
            app.swipeUp()
        }
        QA.log("upcoming matches=\(seen.count)")
    }

    func testDurationFilters() { runDur(["Over 20 minutes", "Under 4 minutes"], q: "cooking") }
    func testDurationUnder() { runDur(["Under 4 minutes"], q: "cooking") }
    func testDurationUnderNews() { runDur(["Under 4 minutes"], q: "news") }
    func runDur(_ opts: [String], q: String) {
        let app = QA.launch(signOut: true)
        QA.tapTab("search", in: app)
        let field = QA.element("search.field", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        QA.type("\(q)\n", into: field, in: app)
        XCTAssertNotNil(QA.firstVideoCard(in: app))
        for opt in opts {
            guard QA.tap("search.filterButton", in: app) else { return }
            XCTAssertTrue(QA.element("search.filterSheet", in: app).waitForExistence(timeout: 10))
            let o = app.descendants(matching: .any)[opt].firstMatch
            for _ in 0..<4 where !(o.exists && o.isHittable) { app.swipeUp() }
            o.tap()
            app.buttons["Apply"].firstMatch.tap()
            _ = QA.firstVideoCard(in: app, timeout: 20)
            let thumbs = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.' AND label CONTAINS ', '"))
            _ = thumbs.firstMatch.waitForExistence(timeout: 15)
            QA.log("\(opt): \(thumbs.allElementsBoundByIndex.prefix(10).map(\.label))")
            QA.shot("dur-\(opt.prefix(4))")
            QA.dumpTree(app, "dur-\(opt.prefix(4))")
        }
    }

    func testChannelPlaylistHeader() {
        let app = QA.launch(signOut: true)
        QA.tapTab("search", in: app)
        let field = QA.element("search.field", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        QA.type("Nintendo of America Direct\n", into: field, in: app)
        guard let card = QA.firstVideoCard(in: app, timeout: 30) else { return XCTFail("no card") }
        let avatar = app.buttons.matching(identifier: card.identifier).allElementsBoundByIndex.first { $0.frame.width < 50 && $0.label != "More actions" }
        QA.log("avatar label='\(avatar?.label ?? "nil")'")
        avatar?.tap()
        XCTAssertTrue(QA.element("channel.followButton", in: app).waitForExistence(timeout: 20), "followButton")
        QA.log("channel.title exists=\(QA.element("channel.title", in: app).exists) label='\(QA.element("channel.title", in: app).label)'")
        QA.shot("ch-1"); QA.dumpTree(app, "ch-tree")
        QA.element("channel.tabPicker", in: app).buttons["Playlists"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Playlist' AND label != 'Playlists'")).firstMatch
        guard row.waitForExistence(timeout: 20) else { return XCTFail("no playlist row") }
        QA.log("row '\(row.label)'")
        row.tap()
        let h = QA.element("playlist.header", in: app)
        XCTAssertTrue(h.waitForExistence(timeout: 20))
        QA.log("playlist.header label='\(h.label)' texts=\(h.staticTexts.allElementsBoundByIndex.map(\.label))")
        QA.shot("pl-header")
    }

    /// QA-009: open Safari from the sheet, return, swipe the sheet down.
    func testSwipeDownAfterSafari() {
        let app = QA.attach()
        QA.tapTab("account", in: app)
        guard QA.tap("account.signIn", in: app, timeout: 10) else { return }
        let open = QA.element("signIn.openPageButton", in: app)
        XCTAssertTrue(open.waitForExistence(timeout: 30))
        open.tap()
        let s = QA.safari()
        QA.log("safari foreground=\(s.wait(for: .runningForeground, timeout: 15))")
        _ = s.webViews.firstMatch.waitForExistence(timeout: 15)
        let back = QA.attach()
        XCTAssertTrue(QA.element("signIn.openPageButton", in: back).waitForExistence(timeout: 15), "sheet still up after return")
        QA.shot("sw1-back")
        let top = back.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        top.press(forDuration: 0.1, thenDragTo: back.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        XCTAssertTrue(QA.wait(QA.element("signIn.openPageButton", in: back), "exists == false", timeout: 8), "sheet swiped away")
        QA.shot("sw2-swiped")
        QA.tapTab("account", in: back)
        QA.log("signIn button hittable after=\(QA.wait(QA.element("account.signIn", in: back), "isHittable == true", timeout: 10)) alerts=\(back.alerts.count)")
    }
}
