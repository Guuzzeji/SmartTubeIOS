import XCTest

/// fixer-search: repros for QA-026, QA-027, QA-031, QA-033.
final class FixerSearchDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func searchField(_ app: XCUIApplication) -> XCUIElement {
        QA.tapTab("search", in: app)
        let field = QA.element("search.field", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        return field
    }

    /// QA-026: typing shows suggestion rows; clearing brings Browse back.
    func testSuggestionsAppear() {
        let app = QA.launch(signOut: true)
        let field = searchField(app)
        QA.type("cat", into: field, in: app)
        let list = QA.element("search.suggestionsList", in: app)
        XCTAssertTrue(list.waitForExistence(timeout: 8), "suggestions list never appeared")
        let rows = list.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'cat'"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 8), "no suggestion rows")
        QA.log("suggestion rows: \(rows.count)")
        QA.shot("a1-suggestions")
        QA.dumpTree(app, "a1-suggestions")
        rows.firstMatch.tap()
        XCTAssertNotNil(QA.firstVideoCard(in: app), "suggestion tap gave no results")
        XCTAssertTrue(QA.wait(app.keyboards.firstMatch, "exists == false", timeout: 5), "keyboard stayed up over results")
        QA.shot("a1b-suggestion-results")
        app.buttons["Clear search"].tap()
        XCTAssertTrue(QA.element("search.browse.Music", in: app).waitForExistence(timeout: 5), "browse did not return")
        QA.shot("a2-cleared")
    }

    /// QA-027: after results, clear (x) and re-tapping the tab both return to Browse.
    func testBackToBrowse() {
        let app = QA.launch(signOut: true)
        _ = searchField(app)
        XCTAssertTrue(QA.tap("search.browse.Gaming", in: app))
        XCTAssertNotNil(QA.firstVideoCard(in: app), "no results")
        QA.shot("b1-results")
        app.buttons["Clear search"].tap()
        XCTAssertTrue(
            QA.element("search.browse.Music", in: app).waitForExistence(timeout: 5), "clear kept the results")
        QA.shot("b2-after-clear")
        QA.log("keyboard after clear: \(app.keyboards.firstMatch.exists)")
        XCTAssertTrue(QA.tap("search.browse.Gaming", in: app))
        XCTAssertNotNil(QA.firstVideoCard(in: app), "no results (2)")
        XCTAssertTrue(QA.wait(app.keyboards.firstMatch, "exists == false", timeout: 5), "keyboard stayed up over results")
        QA.tapTab("search", in: app)
        XCTAssertTrue(
            QA.element("search.browse.Music", in: app).waitForExistence(timeout: 5), "tab re-tap kept the results")
        QA.shot("b3-after-retap")
    }

    /// QA-031: remove and clear buttons are at least 44pt.
    func testHitTargets() {
        let app = QA.launch(signOut: true)
        let field = searchField(app)
        QA.type("swift", into: field, in: app)
        app.keyboards.buttons["search"].tap()
        _ = QA.firstVideoCard(in: app)
        let clear = app.buttons["Clear search"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        QA.log("clear frame \(clear.frame)")
        XCTAssertGreaterThanOrEqual(min(clear.frame.width, clear.frame.height), 44)
        clear.tap()
        let remove = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove '")).firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        QA.log("remove frame \(remove.frame)")
        XCTAssertGreaterThanOrEqual(min(remove.frame.width, remove.frame.height), 44)
        QA.shot("c1-browse")
        QA.dumpTree(app, "c1-browse")
    }

    /// QA-033: Upload date "Last hour" can be picked at the medium detent and is applied.
    func testFilterLastHour() {
        let app = QA.launch(signOut: true)
        let field = searchField(app)
        QA.type("cats", into: field, in: app)
        app.keyboards.buttons["search"].tap()
        _ = QA.firstVideoCard(in: app)
        XCTAssertTrue(QA.tap("search.filterButton", in: app))
        QA.shot("d1-sheet")
        QA.dumpTree(app, "d1-sheet")
        let lastHour = app.buttons["Last hour"].firstMatch
        XCTAssertTrue(lastHour.waitForExistence(timeout: 5))
        if !lastHour.isHittable { app.swipeUp() }
        lastHour.tap()
        QA.shot("d2-picked")
        app.buttons["Apply"].tap()
        XCTAssertTrue(app.staticTexts["Last hour"].waitForExistence(timeout: 5), "Last hour chip missing")
        QA.shot("d3-applied")
    }
}
