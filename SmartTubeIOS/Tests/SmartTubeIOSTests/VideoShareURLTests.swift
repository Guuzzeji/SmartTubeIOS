import Foundation
import Testing

@testable import SmartTubeIOSCore

// MARK: - VideoShareURLTests (#104)
//
// Every Share entry point (VideoRow, the watch page, TOSPlayerView) uses
// Video.shareURL, so this one test locks in a clean link with no tracking params.

@Suite("Video.shareURL (#104)")
struct VideoShareURLTests {

    @Test("shareURL is youtu.be/<id> with no query parameters")
    func shareURLHasNoTrackingParams() {
        let video = Video(id: "dQw4w9WgXcQ", title: "Test", channelTitle: "Test Channel")

        let url = video.shareURL

        #expect(url?.absoluteString == "https://youtu.be/dQw4w9WgXcQ")
        #expect(url?.query == nil, "shareURL must not carry si= or any other tracking query parameter")
    }
}
