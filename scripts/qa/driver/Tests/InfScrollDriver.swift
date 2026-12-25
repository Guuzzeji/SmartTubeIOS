import XCTest

/// Featured tab infinite scroll: the unique set of video cards seen must keep growing
/// as we scroll to the bottom, signed in and signed out.
final class InfScrollDriver: XCTestCase {
    func pause(_ t: TimeInterval) { _ = XCTWaiter().wait(for: [XCTestExpectation()], timeout: t) }

    func cardIDs(_ app: XCUIApplication) -> [String] {
        let q = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'video.card.' AND NOT identifier ENDSWITH '.title'"))
        return q.allElementsBoundByIndex.map { $0.identifier }
    }

    func scrollFeatured(_ app: XCUIApplication, swipes: Int) {
        XCTAssertNotNil(QA.firstVideoCard(in: app), "first page never loaded")
        pause(1)
        var seen = Set(cardIDs(app))
        let firstPage = seen.count
        var milestones: [Int] = []
        for i in 0..<swipes {
            app.swipeUp(velocity: .fast)
            pause(0.8)
            seen.formUnion(cardIDs(app))
            if i % 5 == 4 {
                milestones.append(seen.count)
                QA.shot("scroll-\(i)")
            }
            if app.staticTexts["Can't load more"].exists {
                QA.shot("cant-load-more")
                XCTFail("retry footer shown at swipe \(i)")
                break
            }
        }
        QA.log("firstVisible=\(firstPage) uniqueSeen milestones=\(milestones) total=\(seen.count)")
        QA.shot("scroll-end")
        // One page is ~10-20 cards visible-at-a-time; 40 swipes must reveal many more unique videos.
        XCTAssertGreaterThan(seen.count, max(firstPage * 3, 40), "feed did not keep loading new videos")
    }

    func testSignedIn() {
        let app = QA.launch()
        QA.tapTab("featured", in: app)
        scrollFeatured(app, swipes: 40)
    }

    func testSignedOut() {
        let app = QA.launch(signOut: true)
        QA.tapTab("featured", in: app)
        scrollFeatured(app, swipes: 40)
    }
}
