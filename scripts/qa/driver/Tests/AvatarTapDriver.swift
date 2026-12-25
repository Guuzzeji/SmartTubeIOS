import XCTest

final class AvatarTapDriver: XCTestCase {
    private func avatars(in app: XCUIApplication) -> [XCUIElement] {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.'")).allElementsBoundByIndex
            .filter { $0.frame.width < 50 && $0.label != "More actions" }
    }

    private func tapNth(_ n: Int, tab: String, chip: String? = nil, signOut: Bool = true) {
        let app = QA.launch(["--uitesting-tab=\(tab)"], signOut: signOut)
        if let chip {
            QA.tap("popular.category.\(chip)", in: app)
        }
        XCTAssertNotNil(QA.firstVideoCard(in: app, timeout: 30), "cards")
        let list = avatars(in: app)
        for (i, a) in list.prefix(4).enumerated() {
            QA.log("avatar \(i): label='\(a.label)' enabled=\(a.isEnabled) hittable=\(a.isHittable)")
        }
        QA.dumpTree(app, "\(tab)-tree")
        guard list.count > n else { return XCTFail("fewer than \(n + 1) avatars") }
        list[n].tap()
        let follow = QA.element("channel.followButton", in: app)
        let opened = follow.waitForExistence(timeout: 20)
        QA.shot("\(tab)-after-tap-\(n)")
        if !opened { QA.dumpTree(app, "\(tab)-after-tap-\(n)") }
        XCTAssertTrue(opened, "channel page opened from \(tab) avatar \(n)")
    }

    func testFeaturedSecondAvatar() { tapNth(1, tab: "featured") }
    func testFeaturedSignedIn() { tapNth(1, tab: "featured", signOut: false) }
    func testPopularGamingFirstAvatar() { tapNth(0, tab: "popular", chip: "gaming") }
}
