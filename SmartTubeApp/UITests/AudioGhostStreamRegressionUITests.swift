import XCTest

// MARK: - AudioGhostStreamRegressionUITests
//
// Regression tests for the audio-duplication / ghost-stream bug.
//
// Root causes fixed (May 2026):
//   1. MPRemoteCommandCenter – `addTarget` was never balanced with `removeTarget`.
//      Ghost VMs responded to lock screen "Play", re-starting audio alongside the
//      active player.  Fix: `suspend()` and `stop()` now call `removeAllTargets()`;
//      `resume()` and `loadAsync()` re-register via `setupRemoteCommandCenter()`.
//
//   2. audioSessionObserver – never removed, so stopped VMs responded to
//      interruption-ended notifications and could restart their player.
//      Fix: observer removed in `stop()` and `deinit`.
//
// Requirements:
//   • Network access is required for most tests.
//   • Run on an iOS 17+ simulator with the SmartTubeApp scheme selected.
//   • Launch args: --uitesting  (disables animations).

// MARK: - Suite 1: PlayerView — sequential video loads (ghost stream root cause 1 & 2)

final class PlayerGhostStreamRegressionUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["--uitesting", "--uitesting-disable-tos-player-on-ios"]
        app.launch()
    }

    override func tearDownWithError() throws { app = nil }

    // MARK: - Helpers

    private var backButton: XCUIElement {
        app.buttons["player.backButton"].firstMatch
    }

    private var titleLabel: XCUIElement {
        app.staticTexts["player.titleLabel"].firstMatch
    }

    /// Opens the player from the first Home video card.
    /// Calls XCTFail if the network is unavailable or the player does not open.
    @discardableResult
    private func openPlayerFromHome() throws -> String {
        UITestHelpers.tapTab(named: "Home", in: app)
        guard let card = UITestHelpers.waitForVideoCards(in: app, timeout: 20) else {
            XCTFail("No video cards on Home — network unavailable or feed empty")
            return ""
        }
        guard UITestHelpers.openPlayer(from: card, in: app) else {
            XCTFail("Player did not open within 15 s")
            return ""
        }
        return titleLabel.label
    }

    // MARK: - Tests

    /// Opening two different videos back-to-back must not produce an error banner on
    /// the second video.  Before the fix, the first VM's MPRemoteCommandCenter handler
    /// (and audioSessionObserver) could re-activate the first player's AVAudioSession
    /// while the second video was loading, causing an audio conflict or state corruption
    /// that surfaced as an error banner.
    ///
    // AGENT-POST-RUN-CHECK
    // After this test runs, inspect the app log for the following to determine which playback path was taken:
    //
    // BotGuard primary path (ideal):
    //   grep "[BotGuard].*PO token" "$APP_LOG"          → should show "✅ PO token minted" or "✅ cached PO token"
    //   grep "rqh=1.*pot=.*token available" "$APP_LOG"  → adaptive attempted with BotGuard token
    //   grep "\[webView\]" "$APP_LOG" | wc -l           → should be 0 (WKWebView never triggered)
    //
    // WKWebView fallback path (means primary failed):
    //   grep "⚠️.*webView.*fetching HLS" "$APP_LOG"    → WKWebView was triggered
    //   grep "✅.*webView.*HLS playing" "$APP_LOG"      → WKWebView succeeded
    //
    // exhaustiveRetry triggered (means primary stream failed entirely):
    //   grep "exhaustiveRetry\|Phase -1" "$APP_LOG"     → primary path failed
    //
    // END AGENT-POST-RUN-CHECK
    func testOpenSecondVideoAfterFirstNoErrorBanner() throws {
        let firstTitle = try openPlayerFromHome()
        XCTAssertTrue(
            backButton.waitForExistence(timeout: 5),
            "player.backButton must appear after opening first video")
        backButton.tap()

        // Navigate back to Home and open a second video card.
        UITestHelpers.tapTab(named: "Home", in: app)
        let cards = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'video.card.'"))
        // Tap a different card by picking the second one, or fall back to the first.
        let secondCard: XCUIElement = {
            if cards.count > 1 { return cards.element(boundBy: 1) }
            return cards.firstMatch
        }()
        guard UITestHelpers.openPlayer(from: secondCard, in: app) else {
            XCTFail("Second player did not open within 15 s")
            return
        }

        // Allow a few seconds for any ghost-stream audio conflict to manifest.
        Thread.sleep(forTimeInterval: 5)

        UITestHelpers.assertNoPlayerErrorBanner(in: app, videoTitle: firstTitle)
        XCTAssertEqual(
            app.state, .runningForeground,
            "App must still be running after opening two sequential videos")
    }

    /// Opening two videos back-to-back must not produce an error on the second video,
    /// even when the first video's `playerLog` emits a ghost-resume log line.
    /// This variant uses the next-video button to switch without returning to Home —
    /// the path where `load(video:)` is called directly (skipping `stop()`).
    func testNextVideoButtonNoGhostAudio() throws {
        try openPlayerFromHome()

        // Wait for related videos so the next button is enabled.
        let nextButton = app.buttons["player.nextBtn"].firstMatch
        let deadline = Date().addingTimeInterval(20)
        var nextEnabled = false
        while Date() < deadline {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 1.0)
            if nextButton.waitForExistence(timeout: 3), nextButton.isEnabled {
                nextEnabled = true
                break
            }
        }
        guard nextEnabled else {
            try captureAndSkip(
                "player.nextBtn did not become enabled within 20 s — related videos may not have loaded (network flakiness)",
                in: app)
        }
        nextButton.tap()

        // Wait for the second video to start loading.
        let secondTitle = app.staticTexts["player.titleLabel"].firstMatch
        guard secondTitle.waitForExistence(timeout: 15) else {
            XCTFail("Second video title did not appear after tapping next")
            return
        }

        Thread.sleep(forTimeInterval: 5)
        UITestHelpers.assertNoPlayerErrorBanner(in: app)
        XCTAssertEqual(
            app.state, .runningForeground,
            "App must still be running after next-video navigation")
    }

    /// After opening a video and returning to Home via the back button, the app must
    /// remain in the foreground with no stale audio (crash-free is the testable proxy).
    func testBackFromPlayerNoResidualState() throws {
        try openPlayerFromHome()
        Thread.sleep(forTimeInterval: 3)

        XCTAssertTrue(backButton.waitForExistence(timeout: 5))
        backButton.tap()

        // Home chip bar should be visible — player fully dismissed.
        let chipBar = app.scrollViews["home.chipBar"]
        XCTAssertTrue(
            chipBar.waitForExistence(timeout: 5),
            "home.chipBar should reappear after dismissing the player")
        XCTAssertEqual(
            app.state, .runningForeground,
            "App must still be running after dismissing the player")
    }
}
