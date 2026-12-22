import Foundation
import Testing

@testable import SmartTubeIOSCore

// MARK: - VideoRowMetadataTests
//
// The VideoRow secondary line ("channel · 1.2M views · 3 days ago") and the flattened,
// de-duplicated list every feed renders.

@Suite("Video row metadata")
struct VideoRowMetadataTests {

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("metadata line joins channel, views and age, skipping empty parts")
    func metadataLine() {
        var video = Video(
            id: "a", title: "t", channelTitle: "Chan", viewCount: 1_200_000,
            publishedAt: now.addingTimeInterval(-3 * 86_400))
        #expect(video.metadataLine(now: now) == "Chan · 1.2M views · 3 days ago")
        video.viewCount = nil
        video.publishedAt = nil
        #expect(video.metadataLine(now: now) == "Chan")
    }

    @Test("age: today, one day, live, and the API text for older videos")
    func ageText() {
        var video = Video(id: "a", title: "t", channelTitle: "c", publishedAt: now.addingTimeInterval(-3_600))
        #expect(video.ageText(now: now) == "Today")
        video.publishedAt = now.addingTimeInterval(-86_400)
        #expect(video.ageText(now: now) == "1 day ago")
        video.publishedAt = now.addingTimeInterval(-400 * 86_400)
        video.publishedTimeText = "Streamed 1 year ago"
        #expect(video.ageText(now: now) == "1 year ago")
        video.isLive = true
        #expect(video.ageText(now: now) == "Live")
    }

    @Test("flattening keeps group order and drops repeated ids")
    func flattenedUniqueVideos() {
        let groups = [
            VideoGroup(title: "1", videos: ["a", "b"].map { Video(id: $0, title: $0, channelTitle: "") }),
            VideoGroup(title: "2", videos: ["b", "c"].map { Video(id: $0, title: $0, channelTitle: "") }),
        ]
        #expect(groups.flattenedUniqueVideos.map(\.id) == ["a", "b", "c"])
    }
}
