import XCTest

/// Leader check after wave 1: tab ids resolve, deep-linked video plays, second video opens fast.
final class VerifyWave1Driver: XCTestCase {
    func testTabIdsAndPlayback() {
        let app = QA.launch()
        let search = app.tabBars.buttons["tab.search"].firstMatch
        QA.log("tab.search exists=\(search.waitForExistence(timeout: 8))")
        QA.dumpTree(app, "tabs")

        XCUIDevice.shared.system.open(URL(string: "smarttube://video/dQw4w9WgXcQ")!)
        let title = app.staticTexts["player.titleLabel"].firstMatch
        let t1 = QA.secondsUntilExists(title, timeout: 40)
        QA.log("video1 title after \(t1)s")
        let banner = app.otherElements["player.errorBanner"].firstMatch
        _ = banner.waitForExistence(timeout: 6)
        QA.log("video1 errorBanner=\(banner.exists)")
        QA.shot("video1")
        QA.dumpTree(app, "watch1")

        XCUIDevice.shared.system.open(URL(string: "smarttube://video/9bZkp7q19f0")!)
        let title2 = app.staticTexts["player.titleLabel"].firstMatch
        _ = QA.wait(title2, "label CONTAINS 'GANGNAM' OR label CONTAINS 'Gangnam'", timeout: 40)
        QA.log("video2 title=\(title2.label)")
        _ = banner.waitForExistence(timeout: 6)
        QA.log("video2 errorBanner=\(banner.exists)")
        QA.shot("video2")
    }
}
