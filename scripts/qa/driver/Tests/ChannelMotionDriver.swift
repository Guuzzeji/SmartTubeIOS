import XCTest

final class ChannelMotionDriver: XCTestCase {
    private func openChannel(slow: Bool = qaSlow, signOut: Bool = true) -> XCUIApplication? {
        let app = QA.launch(["--uitesting-tab=featured"], slow: slow, signOut: signOut)
        guard let card = QA.firstVideoCard(in: app, timeout: 30) else {
            XCTFail("no card")
            return nil
        }
        let avatar = app.buttons.matching(identifier: card.identifier).allElementsBoundByIndex.first {
            $0.frame.width < 50 && $0.label != "More actions"
        }
        guard let avatar else {
            XCTFail("no avatar button")
            return nil
        }
        avatar.tap()
        let follow = QA.element("channel.followButton", in: app)
        XCTAssertTrue(follow.waitForExistence(timeout: 30), "channel.followButton")
        return app
    }

    /// Records the Featured tab > channel page appearance in slow motion.
    func testChannelOpen() {
        guard let app = openChannel(slow: true) else { return }
        let follow = QA.element("channel.followButton", in: app)
        _ = QA.wait(follow, "isEnabled == true", timeout: 20)
        QA.shot("channel")
    }

    /// Every control on the channel page responds: Subscribe, tabs, More, description, back.
    func testChannelControls() { controls(signOut: true) }
    func testChannelControlsSignedIn() { controls(signOut: false) }

    private func controls(signOut: Bool) {
        guard let app = openChannel(signOut: signOut) else { return }
        QA.dumpTree(app, "channel-tree")
        let follow = QA.element("channel.followButton", in: app)
        XCTAssertTrue(QA.wait(follow, "isEnabled == true", timeout: 20), "follow enabled")
        let before = follow.label
        follow.tap()
        if before == "Subscribed" {
            // "Subscribed" opens a confirm menu so a stray tap can't unsubscribe.
            QA.shot("unsubscribe-menu")
            let unsub = app.buttons["Unsubscribe"]
            XCTAssertTrue(unsub.waitForExistence(timeout: 5), "unsubscribe menu")
            unsub.tap()
        }
        XCTAssertTrue(QA.wait(follow, "label != '\(before)'", timeout: 10), "subscribe toggled from \(before)")
        QA.log("follow: \(before) -> \(follow.label)")
        // Toggle back so the run leaves the (real) account state as it found it.
        let mid = follow.label
        follow.tap()
        if mid == "Subscribed" {
            let unsub = app.buttons["Unsubscribe"]
            XCTAssertTrue(unsub.waitForExistence(timeout: 5), "unsubscribe menu (restore)")
            unsub.tap()
        }
        XCTAssertTrue(QA.wait(follow, "label == '\(before)'", timeout: 10), "subscribe restored to \(before)")

        let picker = QA.element("channel.tabPicker", in: app)
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.buttons["Playlists"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Playlist' AND label != 'Playlists'"))
            .firstMatch
        let noPlaylists = app.staticTexts["No playlists"]
        XCTAssertTrue(row.waitForExistence(timeout: 20) || noPlaylists.exists, "playlists tab shows content")
        picker.buttons["Videos"].tap()
        XCTAssertTrue(QA.firstVideoCard(in: app, timeout: 10) != nil, "videos tab back")

        let more = QA.element("channel.sponsorBlockButton", in: app)
        XCTAssertTrue(more.waitForExistence(timeout: 5), "more button")
        more.tap()
        let share = app.buttons["Share"]
        XCTAssertTrue(share.waitForExistence(timeout: 5), "more menu opened")
        QA.shot("more-menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()  // dismiss menu
        XCTAssertFalse(share.waitForExistence(timeout: 2), "menu dismissed")

        let desc = app.buttons.allElementsBoundByIndex.first {
            $0.frame.minX == 16 && $0.frame.maxY < follow.frame.minY && $0.frame.minY > more.frame.maxY
        }
        if let desc {
            desc.tap()
            XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5), "about sheet")
            app.buttons["Done"].tap()
        } else {
            QA.log("no description button")
        }

        guard let card = QA.firstVideoCard(in: app, timeout: 10) else { return XCTFail("no card") }
        card.tap()
        let watch = app.descendants(matching: .any).matching(identifier: "watch.page").firstMatch
        XCTAssertTrue(watch.waitForExistence(timeout: 20), "watch page opened")
        QA.shot("watch")
        // Swipe the watch page down to its mini player, back on the channel page.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        XCTAssertTrue(QA.element("channel.tabPicker", in: app).waitForExistence(timeout: 10), "channel page back after dismiss")

        let back = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "back button")
        QA.dumpTree(app, "before-back")
        QA.shot("before-back")
        QA.log("back frame=\(back.frame) label=\(back.label)")
        back.tap()
        XCTAssertTrue(app.navigationBars["Featured"].waitForExistence(timeout: 10), "back to Featured")
        QA.shot("after-back")
    }

    /// Watch page > channel row: the channel page under the mini player takes taps.
    func testChannelFromWatchPage() {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"])
        let row = QA.element("watch.channelRow", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 25))
        _ = QA.wait(row, "isEnabled == true", timeout: 15)
        row.tap()
        let picker = QA.element("channel.tabPicker", in: app)
        XCTAssertTrue(picker.waitForExistence(timeout: 20), "channel page")
        QA.shot("from-watch-channel")
        picker.buttons["Playlists"].tap()
        XCTAssertTrue(QA.wait(picker.buttons["Playlists"], "isSelected == true", timeout: 5), "Playlists selected")
        let more = QA.element("channel.sponsorBlockButton", in: app)
        more.tap()
        let share = app.buttons["Share"]
        XCTAssertTrue(share.waitForExistence(timeout: 5), "more menu opened")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        XCTAssertFalse(share.waitForExistence(timeout: 2), "menu dismissed")
        let back = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "back button")
        back.tap()
        XCTAssertFalse(picker.waitForExistence(timeout: 5), "channel page popped")
        QA.shot("from-watch-after-back")
    }
}
