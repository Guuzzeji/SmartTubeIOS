import XCTest

/// QA-022 (card menu Save → Remove round trip without an add-response token) and
/// QA-098 (toast after removing a row from the Watch later list). Both tests leave
/// Watch later as they found it.
final class FixerWlDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func cardIds(_ app: XCUIApplication) -> [String] {
        let cards = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.'"))
        var seen = Set<String>()
        return cards.allElementsBoundByIndex.map(\.identifier).filter { seen.insert($0).inserted }
    }

    private func more(_ id: String, _ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == 'More actions'", id)).firstMatch
    }

    /// Opens a Featured card's menu whose item reads "Save to Watch later" and saves it.
    private func saveFeaturedCard(_ app: XCUIApplication) -> String? {
        guard QA.firstVideoCard(in: app, timeout: 40) != nil else { return nil }
        for id in cardIds(app).prefix(6) where more(id, app).exists {
            more(id, app).tap()
            let save = app.buttons["Save to Watch later"].firstMatch
            if save.waitForExistence(timeout: 3) {
                QA.log("saving \(id)")
                save.tap()
                return id
            }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()  // close menu
        }
        return nil
    }

    /// Whether the toast pill with `text` shows up (matched by label: it only lives 2 s).
    private func toastShown(_ text: String, _ app: XCUIApplication, timeout: TimeInterval = 15) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'player.toast' AND label == %@", text))
            .firstMatch.waitForExistence(timeout: timeout)
    }

    /// Relaunches on the Account tab and opens Watch later (fresh load from YouTube).
    private func openWatchLater() -> XCUIApplication {
        let app = QA.launch(["--uitesting-tab=account"])
        XCTAssertTrue(QA.element("account.header", in: app).waitForExistence(timeout: 20))
        QA.tap("account.watchLater", in: app, timeout: 15)
        return app
    }

    /// Read-only snapshot of Watch later, to compare before and after.
    func testListState() {
        let app = openWatchLater()
        _ = QA.firstVideoCard(in: app, timeout: 30)
        QA.shot("s-wl")
        QA.log("WL ids=\(cardIds(app))")
    }

    // MARK: QA-022
    func testCardRoundTrip() {
        let app = QA.launch(["--uitesting-tab=featured"])
        guard let id = saveFeaturedCard(app) else { return XCTFail("no savable card") }
        let t1 = toastShown("Saved to Watch later", app)
        QA.log("toast1 saved=\(t1)")
        XCTAssertTrue(t1, "save toast")
        QA.shot("r1-saved")
        _ = QA.wait(QA.element("player.toast", in: app), "exists == false", timeout: 10)
        more(id, app).tap()
        let rm = app.buttons["Remove from Watch later"].firstMatch
        XCTAssertTrue(rm.waitForExistence(timeout: 5), "menu offers Remove after a save")
        QA.shot("r2-menu-remove")
        rm.tap()
        let t2 = toastShown("Removed from Watch later", app)
        QA.shot("r3-removed")
        QA.log("toast2 removed=\(t2) alert=\(app.alerts.firstMatch.exists ? app.alerts.firstMatch.label : "none")")
        XCTAssertTrue(t2, "remove toast")
        _ = QA.wait(QA.element("player.toast", in: app), "exists == false", timeout: 10)
        more(id, app).tap()
        XCTAssertTrue(app.buttons["Save to Watch later"].firstMatch.waitForExistence(timeout: 5), "menu back to Save")
        let wl = openWatchLater()
        _ = QA.firstVideoCard(in: wl, timeout: 30)
        QA.shot("r4-wl-list")
        QA.log("WL ids=\(cardIds(wl).prefix(8))")
        XCTAssertFalse(QA.element(id, in: wl).exists, "removed video not listed in Watch later")
    }

    // MARK: QA-098
    func testListRemoveToast() {
        let app = QA.launch(["--uitesting-tab=featured"])
        guard let id = saveFeaturedCard(app) else { return XCTFail("no savable card") }
        QA.log("toast1 saved=\(toastShown("Saved to Watch later", app))")
        // In-app, not a relaunch: the session's save covers YouTube's index lag (#157).
        QA.tapTab("account", in: app)
        XCTAssertTrue(QA.element("account.header", in: app).waitForExistence(timeout: 20))
        QA.tap("account.watchLater", in: app, timeout: 15)
        let row = QA.element(id, in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 30), "saved video listed")
        QA.shot("l1-wl-list")
        more(id, app).tap()
        let rm = app.buttons["Remove from Watch later"].firstMatch
        XCTAssertTrue(rm.waitForExistence(timeout: 5))
        rm.tap()
        let t = toastShown("Removed from Watch later", app)
        QA.shot("l2-after-remove")
        QA.log("list toast=\(t) row gone=\(QA.wait(row, "exists == false", timeout: 8))")
        XCTAssertTrue(t, "list remove toast")
    }

    /// Same, on a row YouTube listed itself (fresh launch, own entry token). The 2 s toast can
    /// outrun the tree snapshot on a freshly loaded list, so this only logs; run it under
    /// scripts/qa/record.sh to see the toast in the frames.
    func testListRemoveToastFresh() {
        let featured = QA.launch(["--uitesting-tab=featured"])
        guard let id = saveFeaturedCard(featured) else { return XCTFail("no savable card") }
        QA.log("toast1 saved=\(toastShown("Saved to Watch later", featured))")
        let app = openWatchLater()
        let row = QA.element(id, in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 30), "saved video listed after relaunch")
        more(id, app).tap()
        let rm = app.buttons["Remove from Watch later"].firstMatch
        XCTAssertTrue(rm.waitForExistence(timeout: 5))
        rm.tap()
        let t = toastShown("Removed from Watch later", app)
        QA.shot("f2-after-remove")
        QA.log("fresh list toast=\(t) row gone=\(QA.wait(row, "exists == false", timeout: 8))")
    }
}
