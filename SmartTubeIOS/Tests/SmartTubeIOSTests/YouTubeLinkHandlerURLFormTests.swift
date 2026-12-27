import Foundation
import Testing

@testable import SmartTubeIOSCore

@Suite("YouTubeLinkHandler URL forms")
struct YouTubeLinkHandlerURLFormTests {

    private static let testID = "dQw4w9WgXcQ"

    @Test("www.youtube.com/watch?v= is handled by YouTubeLinkHandler")
    func wwwWatchURL() {
        let url = URL(string: "https://www.youtube.com/watch?v=\(Self.testID)")!
        #expect(YouTubeLinkHandler.videoID(from: url) == Self.testID)
    }

    @Test("m.youtube.com/watch?v= is handled by YouTubeLinkHandler")
    func mobileWatchURL() {
        let url = URL(string: "https://m.youtube.com/watch?v=\(Self.testID)")!
        #expect(YouTubeLinkHandler.videoID(from: url) == Self.testID)
    }

    @Test("youtube.com/shorts/<id> is handled by YouTubeLinkHandler")
    func shortsURL() {
        let url = URL(string: "https://www.youtube.com/shorts/\(Self.testID)")!
        #expect(YouTubeLinkHandler.videoID(from: url) == Self.testID)
    }

    @Test("music.youtube.com/watch?v= is handled by YouTubeLinkHandler")
    func musicWatchURL() {
        let url = URL(string: "https://music.youtube.com/watch?v=\(Self.testID)")!
        #expect(YouTubeLinkHandler.videoID(from: url) == Self.testID)
    }

    @Test("youtu.be/<id> is handled by YouTubeLinkHandler")
    func youtuBeURL() {
        let url = URL(string: "https://youtu.be/\(Self.testID)")!
        #expect(YouTubeLinkHandler.videoID(from: url) == Self.testID)
    }

    @Test("youtube.com channel page has no video ID")
    func channelPageReturnsNil() {
        let url = URL(string: "https://www.youtube.com/channel/UCxxxxxxxxxxxxxx")!
        #expect(YouTubeLinkHandler.videoID(from: url) == nil)
    }

    @Test("youtube.com home page has no video ID")
    func homePageReturnsNil() {
        let url = URL(string: "https://www.youtube.com/")!
        #expect(YouTubeLinkHandler.videoID(from: url) == nil)
    }
}
