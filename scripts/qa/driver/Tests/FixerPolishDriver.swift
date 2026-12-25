import XCTest

final class FixerPolishDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    /// QA-092: card labels read "channel, views · age" — no double space, no leading bullet.
    func testCardLabels() {
        let app = QA.launch(["--uitesting-tab=featured"], signOut: true)
        XCTAssertNotNil(QA.firstVideoCard(in: app))
        QA.dumpTree(app, "092-featured")
        // Buttons and the combined metadata element; the raw Text pieces under them are not read.
        let labels = (app.buttons.allElementsBoundByIndex.prefix(80) + app.otherElements.allElementsBoundByIndex.prefix(120)).map(\.label)
        let stats = labels.filter { $0.contains("views") }
        QA.log("092 stat labels: \(stats.prefix(4))")
        XCTAssertFalse(stats.isEmpty, "no stat labels")
        for label in stats {
            XCTAssertFalse(label.contains("  "), "double space: '\(label)'")
            XCTAssertFalse(
                label.contains(", ·") || label.hasPrefix("·") || label.hasPrefix(" ·"), "stray bullet: '\(label)'")
        }
    }

    /// QA-072: channel > Playlists > open one; the rows' metadata line is one line, views and age whole.
    func testChannelPlaylistRows() {
        let app = QA.launch(["--uitesting-tab=search"], signOut: true)
        let field = QA.element("search.field", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        QA.type("Nintendo of America Direct\n", into: field, in: app)
        guard let card = QA.firstVideoCard(in: app, timeout: 30) else { return XCTFail("no card") }
        let avatar = app.buttons.matching(identifier: card.identifier).allElementsBoundByIndex.first {
            $0.frame.width < 50 && $0.label != "More actions"
        }
        guard let avatar else { return XCTFail("no avatar button") }
        avatar.tap()
        let follow = QA.element("channel.followButton", in: app)
        XCTAssertTrue(follow.waitForExistence(timeout: 20), "channel.followButton")
        QA.log("025 signed-out pill '\(follow.label)' enabled=\(follow.isEnabled)")
        let picker = QA.element("channel.tabPicker", in: app)
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        picker.buttons["Playlists"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Playlist' AND label != 'Playlists'"))
            .firstMatch
        guard row.waitForExistence(timeout: 20) else { return XCTFail("no playlist rows") }
        row.tap()
        XCTAssertTrue(QA.element("playlist.header", in: app).waitForExistence(timeout: 20), "playlist.header")
        _ = QA.firstVideoCard(in: app, timeout: 20)
        QA.shot("072-playlist")
        QA.dumpTree(app, "072-playlist")
    }
}
