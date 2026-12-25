import XCTest

/// fixer-perf-feeds: PERF-AUDIT Top-10 #4 (launch loads Home 2–3×, signed-out flash),
/// URLCache, tab switch. Signed in. Run before and after the fix and compare `[qa]` lines.
final class FixerPerfFeedsDriver: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    /// Cold launch ×3: seconds from launch to the first Featured card, and whether that
    /// first card is wiped within 8 s (a signed-out flash or a token-driven reload).
    func testColdLaunchToFirstFeaturedCard() {
        var times: [Double] = []
        for run in 1...3 {
            let start = Date()
            let app = QA.launch()
            guard let first = QA.firstVideoCard(in: app, timeout: 30) else {
                XCTFail("run \(run): no Featured card")
                continue
            }
            let seconds = Date().timeIntervalSince(start)
            times.append(seconds)
            let id = first.identifier
            let card = app.descendants(matching: .any)[id].firstMatch
            let wiped = QA.wait(card, "exists == false", timeout: 8)
            QA.log(
                String(format: "launch run %d: first card %.2fs id=%@ wipedWithin8s=%@", run, seconds, id, "\(wiped)"))
            if run == 1 { QA.shot("launch-run1") }
            XCTAssertFalse(wiped, "run \(run): first Featured card was replaced after it appeared")
            app.terminate()
        }
        let avg = times.reduce(0, +) / Double(max(times.count, 1))
        QA.log(String(format: "launch avg %.2fs over %d runs", avg, times.count))
    }

    /// Featured → Popular → Featured: seconds to the first card on each step; Featured
    /// must come back with the same first card (no reload).
    func testTabSwitchFeaturedPopularFeatured() {
        let app = QA.launch()
        guard let first = QA.firstVideoCard(in: app, timeout: 30) else { return XCTFail("no Featured card") }
        let featuredID = first.identifier

        var start = Date()
        QA.tapTab("popular", in: app)
        // The list's own identifier is not exposed; the Music chip marks the Popular page.
        XCTAssertTrue(QA.element("popular.category.music", in: app).waitForExistence(timeout: 10), "no Popular chips")
        let popularCard = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.' AND identifier != %@", featuredID))
            .firstMatch
        XCTAssertTrue(popularCard.waitForExistence(timeout: 20), "no Popular card")
        QA.log(String(format: "tab featured->popular first card %.2fs", Date().timeIntervalSince(start)))
        QA.shot("tab-popular")

        start = Date()
        QA.tapTab("featured", in: app)
        let back = app.descendants(matching: .any)[featuredID].firstMatch
        let same = back.waitForExistence(timeout: 10)
        QA.log(
            String(
                format: "tab popular->featured same first card %@ in %.2fs", "\(same)", Date().timeIntervalSince(start))
        )
        XCTAssertTrue(same, "Featured did not come back with the same first card")
        QA.shot("tab-featured-back")
    }

    /// Signed out: Featured still loads (it no longer waits for a token).
    func testSignedOutFeatured() {
        let app = QA.launch(signOut: true)
        XCTAssertNotNil(QA.firstVideoCard(in: app, timeout: 30), "signed-out Featured has no card")
        QA.shot("signed-out-featured")
    }

    /// Channel page (shared API, header and videos together) and the watch page (comments
    /// after the stream) still load.
    func testChannelAndWatch() {
        let app = QA.launch(["--uitesting-deeplink-channel=UCBR8-60-B28hp2BmDPdntcQ"])
        XCTAssertTrue(QA.element("channel.header", in: app).waitForExistence(timeout: 20), "no channel header")
        XCTAssertNotNil(QA.firstVideoCard(in: app, timeout: 20), "channel has no videos")
        QA.shot("channel")
        app.terminate()
        let watch = QA.launch(["--uitesting-deeplink-video=dQw4w9WgXcQ"])
        XCTAssertTrue(QA.element("watch.commentsRow", in: watch).waitForExistence(timeout: 30), "no comments row")
        QA.shot("watch")
    }

    /// Signing out replaces Featured's personal Home with the signed-out feed. Leaves the
    /// sim signed out: re-sign in with FixerAuthDriver/testSignIn.
    func testSignOutReplacesFeatured() {
        let app = QA.launch()
        guard let first = QA.firstVideoCard(in: app, timeout: 30) else { return XCTFail("no Featured card") }
        let personalID = first.identifier
        QA.shot("signout-0-personal")
        QA.tapTab("account", in: app)
        let header = QA.element("account.header", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 15), "not signed in")
        header.tap()
        let out = app.buttons["Sign out of this account"].firstMatch
        XCTAssertTrue(out.waitForExistence(timeout: 10))
        out.tap()
        XCTAssertTrue(QA.element("account.signIn", in: app).waitForExistence(timeout: 10), "not signed out")
        QA.tapTab("featured", in: app)
        let old = app.descendants(matching: .any)[personalID].firstMatch
        let replaced = QA.wait(old, "exists == false", timeout: 15)
        let newFirst = QA.firstVideoCard(in: app, timeout: 30)
        QA.log("signout personal card gone=\(replaced) new first=\(newFirst?.identifier ?? "none") was=\(personalID)")
        QA.shot("signout-1-featured")
        XCTAssertTrue(replaced, "Featured kept the personal feed after sign out")
        XCTAssertNotNil(newFirst, "no signed-out Featured card")
    }
}
