import XCTest

/// fixer-lists: QA-064 (duration filter), QA-032 (avatar label, channel header ids), QA-036 (playlist
/// header), QA-056 (account playlists), QA-057 (save sheet). Sign-in recipe copied from ExplorerSigninDriver.
final class FixerListsDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    // MARK: Signed out

    /// QA-064: "Over 20 minutes" must return long videos (it used to send the 4–20 value).
    func testDurationFilter() {
        let app = QA.launch(signOut: true)
        QA.tapTab("search", in: app)
        let field = QA.element("search.field", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        QA.type("news\n", into: field, in: app)
        XCTAssertNotNil(QA.firstVideoCard(in: app), "no results")
        guard QA.tap("search.filterButton", in: app) else { return }
        let sheet = QA.element("search.filterSheet", in: app)
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        let long = app.descendants(matching: .any)["Over 20 minutes"].firstMatch
        for _ in 0..<4 where !(long.exists && long.isHittable) { app.swipeUp() }
        long.tap()
        app.buttons["Apply"].firstMatch.tap()
        _ = QA.firstVideoCard(in: app, timeout: 20)
        // The thumbnail button's label ends with the spoken duration.
        let thumbs = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'video.card.' AND label CONTAINS ', '"))
        _ = thumbs.firstMatch.waitForExistence(timeout: 15)
        let labels = thumbs.allElementsBoundByIndex.prefix(8).map(\.label)
        QA.log("over-20 results: \(labels)")
        QA.shot("d1-over20")
        QA.dumpTree(app, "d1-over20")
    }

    /// QA-032 + QA-036: card avatar has a label; channel header controls keep their ids;
    /// a channel playlist opens with a header.
    func testChannelAndPlaylistHeader() {
        let app = QA.launch(signOut: true)
        QA.tapTab("search", in: app)
        let field = QA.element("search.field", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        QA.type("Nintendo of America Direct\n", into: field, in: app)
        guard let card = QA.firstVideoCard(in: app, timeout: 30) else { return XCTFail("no card") }
        let cardID = card.identifier
        let avatar = app.buttons.matching(identifier: cardID).allElementsBoundByIndex.first {
            $0.frame.width < 50 && $0.label != "More actions"
        }
        QA.log("avatar label='\(avatar?.label ?? "nil")'")
        QA.dumpTree(app, "c0-featured")
        guard let avatar else { return XCTFail("no avatar button") }
        avatar.tap()
        let follow = QA.element("channel.followButton", in: app)
        XCTAssertTrue(follow.waitForExistence(timeout: 20), "channel.followButton")
        XCTAssertTrue(QA.element("channel.sponsorBlockButton", in: app).exists, "channel.sponsorBlockButton")
        XCTAssertTrue(QA.element("channel.title", in: app).exists, "channel.title")
        QA.shot("c1-channel")
        QA.dumpTree(app, "c1-channel")
        let picker = QA.element("channel.tabPicker", in: app)
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        picker.buttons["Playlists"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Playlist' AND label != 'Playlists'")).firstMatch
        guard row.waitForExistence(timeout: 20) else {
            QA.dumpTree(app, "c2-no-playlists")
            return XCTFail("no playlist rows")
        }
        QA.log("playlist row '\(row.label)'")
        row.tap()
        let header = QA.element("playlist.header", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 20), "playlist.header")
        _ = QA.firstVideoCard(in: app, timeout: 20)
        QA.shot("c3-playlist")
        QA.dumpTree(app, "c3-playlist")
    }

    // MARK: Signed in

    static let googleButtons = ["Continue", "Connect", "Next", "Allow", "Confirm", "Yes"]
    static let accountLabel = "Spooder Man"

    /// Walks Google's device page in Safari. Returns true on the success page.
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

    func testSignIn() {
        let app = QA.launch(["--uitesting-tab=account"])
        XCTAssertTrue(QA.element("account.list", in: app).waitForExistence(timeout: 15))
        if QA.element("account.header", in: app).exists { return QA.log("already signed in") }
        guard QA.tap("account.signIn", in: app) else { return }
        let open = QA.element("signIn.openPageButton", in: app)
        XCTAssertTrue(open.waitForExistence(timeout: 30), "open page button")
        open.tap()
        QA.log("google flow ok=\(Self.driveGoogle(QA.safari(), prefix: "s01"))")
        let back = QA.attach()
        let header = QA.element("account.header", in: back)
        QA.log("signed-in header after \(QA.secondsUntilExists(header, timeout: 60))s")
        XCTAssertTrue(header.exists, "signed in")
        QA.shot("s02-signed-in")
    }

    /// QA-056: rows show "N videos" or no subtitle; Watch Later has a real thumbnail.
    func testAccountPlaylists() {
        let app = QA.launch(["--uitesting-tab=account"])
        XCTAssertTrue(QA.element("account.header", in: app).waitForExistence(timeout: 20), "signed in")
        guard QA.tap("account.playlists", in: app, timeout: 15) else { return }
        _ = QA.firstVideoCard(in: app, timeout: 30)
        QA.shot("p1-playlists")
        QA.dumpTree(app, "p1-playlists")
    }

    /// QA-057: the sheet is "Save to playlist" and has no Liked videos row.
    func testSaveSheet() {
        let app = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"])
        let save = QA.element("watch.playlistButton", in: app)
        XCTAssertTrue(save.waitForExistence(timeout: 30), "save chip")
        if !save.isHittable { app.buttons["Comments"].firstMatch.swipeLeft() }
        if !save.isHittable { app.buttons["Comments"].firstMatch.swipeLeft() }
        save.tap()
        XCTAssertTrue(app.navigationBars["Save to playlist"].waitForExistence(timeout: 15), "title")
        _ = app.cells.firstMatch.waitForExistence(timeout: 20)
        XCTAssertFalse(app.buttons["Liked videos"].exists, "Liked videos listed")
        QA.shot("v1-save-sheet")
        QA.dumpTree(app, "v1-save-sheet")
        app.buttons["Cancel"].firstMatch.tap()
    }
}
