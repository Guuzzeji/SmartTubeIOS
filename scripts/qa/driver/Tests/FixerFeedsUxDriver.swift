import XCTest

/// fixer-feeds-ux repros: QA-028 (Short in Featured/Gaming), QA-029 (Popular chips),
/// QA-034 (tab re-tap after scroll), QA-035 (metadata line), QA-043 (cold-launch empty flash).
final class FixerFeedsUxDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func cardIDs(_ app: XCUIApplication) -> [String] {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.' AND NOT identifier ENDSWITH '.title'"))
            .allElementsBoundByIndex.map(\.identifier)
    }

    /// QA-028: no 0:16 Short anywhere in Featured or Popular > Gaming.
    func testNoShortsInFeaturedOrGaming() {
        let app = QA.launch(signOut: true)
        XCTAssertNotNil(QA.firstVideoCard(in: app))
        QA.shot("028-featured")
        XCTAssertFalse(cardIDs(app).contains("video.card._SZeMeVJtdQ"), "Short in Featured")
        QA.tapTab("popular", in: app)
        XCTAssertTrue(QA.tap("popular.category.gaming", in: app))
        XCTAssertNotNil(QA.firstVideoCard(in: app))
        QA.shot("028-gaming")
        XCTAssertFalse(cardIDs(app).contains("video.card._SZeMeVJtdQ"), "Short in Gaming")
    }

    /// QA-029: title stays "Popular"; chips select a category and follow the swipe.
    func testPopularChips() {
        let app = QA.launch(["--uitesting-tab=popular"], signOut: true)
        XCTAssertNotNil(QA.firstVideoCard(in: app))
        XCTAssertTrue(app.navigationBars["Popular"].waitForExistence(timeout: 5), "title is not Popular")
        let music = QA.element("popular.category.music", in: app)
        let live = QA.element("popular.category.live", in: app)
        let gaming = QA.element("popular.category.gaming", in: app)
        XCTAssertTrue(music.waitForExistence(timeout: 5))
        XCTAssertTrue(music.isSelected, "Music not selected at launch")
        QA.shot("029-music")
        live.tap()
        XCTAssertTrue(QA.wait(live, "selected == true"), "Live chip not selected after tap")
        XCTAssertNotNil(QA.firstVideoCard(in: app))
        QA.shot("029-live")
        // Swipe right once: Live → Gaming, and the chip follows.
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.55))
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.55))
        left.press(forDuration: 0.05, thenDragTo: right)
        XCTAssertTrue(QA.wait(gaming, "selected == true"), "Gaming chip not selected after swipe")
        XCTAssertTrue(app.navigationBars["Popular"].exists)
        QA.shot("029-swiped-gaming")
        QA.dumpTree(app, "029-tree")
    }

    /// QA-034: after scrolling, how many tab taps until Featured is back at the top.
    func testTabRetapScrollsToTop() {
        let app = QA.launch(signOut: true)
        guard let first = QA.firstVideoCard(in: app) else { return XCTFail("no cards") }
        let firstID = first.identifier
        for _ in 0..<4 { app.swipeUp() }
        QA.shot("034-scrolled")
        QA.tapTab("featured", in: app)
        let topCard = app.descendants(matching: .any)[firstID].firstMatch
        let afterOne = QA.wait(topCard, "hittable == true", timeout: 3)
        QA.log("034 at top after first tap: \(afterOne)")
        QA.shot("034-after-1st-tap")
        if !afterOne {
            QA.tapTab("featured", in: app)
            QA.log("034 at top after second tap: \(QA.wait(topCard, "hittable == true", timeout: 3))")
            QA.shot("034-after-2nd-tap")
        }
    }

    /// QA-035: Popular cards with long channel names; check views are not cut in the shot.
    /// (Playlist rows: open Nintendo of America > Playlists > first playlist by hand.)
    func testMetadataLines() {
        let app = QA.launch(["--uitesting-tab=popular"], signOut: true)
        XCTAssertNotNil(QA.firstVideoCard(in: app))
        let lines = app.staticTexts.matching(NSPredicate(format: "label CONTAINS ' views'"))
        QA.log("035 card lines \(lines.allElementsBoundByIndex.prefix(4).map(\.label))")
        QA.shot("035-popular")
    }

    /// QA-043: the cold-launch first frames show the skeleton, never "No videos yet".
    func testColdLaunchNoEmptyFlash() {
        let app = QA.launch(slow: true, signOut: true)
        let empty = QA.element("feed.emptyState", in: app)
        // Poll the empty state for the first seconds of launch; it must never appear.
        let appeared = empty.waitForExistence(timeout: 4)
        QA.shot("043-launch")
        XCTAssertFalse(appeared, "No videos yet flashed on cold launch")
        XCTAssertNotNil(QA.firstVideoCard(in: app))
    }
}
