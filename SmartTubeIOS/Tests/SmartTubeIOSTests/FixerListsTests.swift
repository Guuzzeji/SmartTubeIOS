import Foundation
import Testing

@testable import SmartTubeIOSCore

// MARK: - FixerListsTests
//
// QA-058 (upcoming streams), QA-062 (portrait-source Shorts on lockup/tile),
// QA-056 (playlist tile counts), QA-064 (search filter params).

private func section(_ items: [[String: Any]]) -> [String: Any] {
    ["contents": ["sectionListRenderer": ["contents": [["itemSectionRenderer": ["contents": items]]]]]]
}

/// A 16:9 crop whose sqp names a 1080×1920 source (a pillarboxed Short).
private let portraitThumb = "https://i.ytimg.com/vi/x/hq720.jpg?sqp=-oaymwEO8quKqQMI-AG4CIACgA8"
private let landscapeThumb = "https://i.ytimg.com/vi/x/hq720.jpg"

private func line(_ text: String) -> [String: Any] {
    ["lineRenderer": ["items": [["lineItemRenderer": ["text": ["simpleText": text]]]]]]
}

private func tile(
    id: String, lines: [[String: Any]], thumb: String = landscapeThumb, length: String? = nil
)
    -> [String: Any]
{
    var header: [String: Any] = ["thumbnail": ["thumbnails": [["url": thumb, "width": 1280, "height": 720]]]]
    if let length {
        header["thumbnailOverlays"] = [["thumbnailOverlayTimeStatusRenderer": ["text": ["simpleText": length]]]]
    }
    return [
        "tileRenderer": [
            "contentType": "TILE_CONTENT_TYPE_VIDEO",
            "onSelectCommand": ["watchEndpoint": ["videoId": id]],
            "header": ["tileHeaderRenderer": header],
            "metadata": ["tileMetadataRenderer": ["title": ["simpleText": "T"], "lines": lines]],
        ] as [String: Any]
    ]
}

private func lockup(id: String, thumb: String, badge: String) -> [String: Any] {
    [
        "lockupViewModel": [
            "rendererContext": ["commandContext": ["onTap": ["innertubeCommand": ["watchEndpoint": ["videoId": id]]]]],
            "metadata": ["lockupMetadataViewModel": ["title": ["content": "T"]]],
            "contentImage": [
                "thumbnailViewModel": [
                    "image": ["sources": [["url": thumb, "width": 1280, "height": 720]]],
                    "overlays": [
                        ["thumbnailBottomOverlayViewModel": ["badges": [["thumbnailBadgeViewModel": ["text": badge]]]]]
                    ],
                ]
            ],
        ] as [String: Any]
    ]
}

@Suite("QA-058 upcoming streams")
struct UpcomingStreamParsingTests {

    @Test("A scheduled TV tile is upcoming with no view count from the date's digits")
    func upcomingTile() async throws {
        let json = section([
            tile(id: "9omOtcyqI6s", lines: [line("Brett Malinowski"), line("Scheduled for 12/23/26, 10:00 AM")])
        ])
        let video = try #require(try await InnerTubeAPI().parseVideoGroupForTesting(json, title: nil).videos.first)
        #expect(video.isUpcoming)
        #expect(!video.isLive)
        #expect(video.viewCount == nil)
        #expect(video.ageText()?.hasPrefix("Scheduled for") == true)
    }

    @Test("A WEB videoRenderer with upcomingEventData is upcoming, dated at startTime, no 'waiting' count")
    func upcomingVideoRenderer() async throws {
        let renderer: [String: Any] = [
            "videoId": "upcomingAAA",
            "title": ["runs": [["text": "Stream"]]],
            "upcomingEventData": ["startTime": "1798020000"],
            "viewCountText": ["runs": [["text": "1,234"], ["text": " waiting"]]],
            "badges": [["metadataBadgeRenderer": ["style": "BADGE_STYLE_TYPE_SIMPLE", "label": "Upcoming"]]],
        ]
        let json = section([["videoRenderer": renderer]])
        let video = try #require(try await InnerTubeAPI().parseVideoGroupForTesting(json, title: nil).videos.first)
        #expect(video.isUpcoming)
        #expect(!video.isLive)
        #expect(video.viewCount == nil)
        #expect(video.publishedAt == Date(timeIntervalSince1970: 1_798_020_000))
    }

    @Test("A plain tile keeps its view count")
    func plainTileKeepsViews() async throws {
        let json = section([tile(id: "plainAAAAAA", lines: [line("Chan"), line("1.2K views")])])
        let video = try #require(try await InnerTubeAPI().parseVideoGroupForTesting(json, title: nil).videos.first)
        #expect(!video.isUpcoming)
        #expect(video.viewCount == 1_200)
    }
}

@Suite("QA-062 portrait-source Shorts on lockup and tile")
struct PortraitSourceShortsTests {

    @Test("lockupViewModel with a portrait-source sqp and Short length is dropped; landscape stays")
    func lockupShorts() async throws {
        let json = section([
            lockup(id: "shortAAAAAA", thumb: portraitThumb, badge: "0:45"),
            lockup(id: "videoAAAAAA", thumb: landscapeThumb, badge: "0:45"),
            lockup(id: "longAAAAAAA", thumb: portraitThumb, badge: "12:00"),
        ])
        let ids = try await InnerTubeAPI().parseVideoGroupForTesting(json, title: nil).videos.map(\.id)
        #expect(ids == ["videoAAAAAA", "longAAAAAAA"])
    }

    @Test("tileRenderer with a portrait-source sqp and Short length is dropped; landscape stays")
    func tileShorts() async throws {
        let json = section([
            tile(id: "shortAAAAAA", lines: [], thumb: portraitThumb, length: "0:45"),
            tile(id: "videoAAAAAA", lines: [], thumb: landscapeThumb, length: "0:45"),
        ])
        let ids = try await InnerTubeAPI().parseVideoGroupForTesting(json, title: nil).videos.map(\.id)
        #expect(ids == ["videoAAAAAA"])
    }
}

@Suite("QA-056 playlist tile counts")
struct PlaylistTileCountTests {

    private func playlistTile(_ lines: [[String: Any]], overlays: [[String: Any]] = []) -> [String: Any] {
        [
            "tileRenderer": [
                "onSelectCommand": ["browseEndpoint": ["browseId": "VLPLabc"]],
                "header": ["tileHeaderRenderer": ["thumbnailOverlays": overlays]],
                "metadata": ["tileMetadataRenderer": ["title": ["simpleText": "Learning"], "lines": lines]],
            ] as [String: Any]
        ]
    }

    @Test("count from a metadata line")
    func fromLine() async throws {
        let json = section([playlistTile([line("Private"), line("12 videos")])])
        let playlist = try #require(try await InnerTubeAPI().parsePlaylistsForTesting(json).first)
        #expect(playlist.videoCount == 12)
    }

    @Test("count from a thumbnail overlay")
    func fromOverlay() async throws {
        let json = section([
            playlistTile(
                [line("Updated today")],
                overlays: [["thumbnailOverlayBottomPanelRenderer": ["text": ["simpleText": "1,024 videos"]]]])
        ])
        let playlist = try #require(try await InnerTubeAPI().parsePlaylistsForTesting(json).first)
        #expect(playlist.videoCount == 1_024)
    }

    @Test("no count text leaves it nil (the row hides its subtitle)")
    func noCount() async throws {
        let json = section([playlistTile([line("Updated today")])])
        let playlist = try #require(try await InnerTubeAPI().parsePlaylistsForTesting(json).first)
        #expect(playlist.videoCount == nil)
    }
}

@Suite("QA-064 search filter params match YouTube's")
struct SearchFilterKnownParamsTests {

    @Test(
        "upload date, type and duration encode to YouTube's sp values",
        arguments: [
            (SearchFilter(uploadDate: .today), "EgIIAg=="),
            (SearchFilter(uploadDate: .thisWeek), "EgIIAw=="),
            (SearchFilter(uploadDate: .thisMonth), "EgIIBA=="),
            (SearchFilter(uploadDate: .thisYear), "EgIIBQ=="),
            (SearchFilter(type: .video), "EgIQAQ=="),
            (SearchFilter(type: .channel), "EgIQAg=="),
            (SearchFilter(type: .playlist), "EgIQAw=="),
            (SearchFilter(duration: .short), "EgIYAQ=="),
            (SearchFilter(duration: .medium), "EgIYAw=="),
            (SearchFilter(duration: .long), "EgIYAg=="),
            (SearchFilter(sortOrder: .viewCount), "CAM="),
            (SearchFilter(sortOrder: .uploadDate, uploadDate: .today), "CAISAggC"),
        ])
    func knownValues(filter: SearchFilter, expected: String) {
        #expect(filter.encodedParams() == expected)
    }

    @Test("QA-093: no Last hour option (YouTube back-fills it)")
    func noLastHour() {
        #expect(
            SearchFilter.UploadDate.allCases.map(\.label) == [
                "Anytime", "Today", "This week", "This month", "This year",
            ])
    }
}

@Suite("Feed card avatars")
struct FeedCardAvatarParsingTests {

    private func avatarLockup(image: [String: Any]) -> [String: Any] {
        [
            "lockupViewModel": [
                "rendererContext": [
                    "commandContext": ["onTap": ["innertubeCommand": ["watchEndpoint": ["videoId": "videoAAAAAA"]]]]
                ],
                "metadata": ["lockupMetadataViewModel": ["title": ["content": "T"], "image": image]],
                "contentImage": [
                    "thumbnailViewModel": [
                        "image": ["sources": [["url": landscapeThumb, "width": 1280, "height": 720]]]
                    ]
                ],
            ] as [String: Any]
        ]
    }

    private func avatarViewModel(_ url: String) -> [String: Any] {
        ["avatarViewModel": ["image": ["sources": [["url": url]]]]]
    }

    @Test("decoratedAvatarViewModel gives the channel avatar")
    func decorated() async throws {
        let json = section([
            avatarLockup(image: ["decoratedAvatarViewModel": ["avatar": avatarViewModel("https://a/1")]])
        ])
        let video = try #require(try await InnerTubeAPI().parseVideoGroupForTesting(json, title: nil).videos.first)
        #expect(video.channelAvatarURL?.absoluteString == "https://a/1")
    }

    @Test("avatarStackViewModel (collaboration upload) gives the first avatar")
    func stacked() async throws {
        let stack: [String: Any] = [
            "avatars": [avatarViewModel("https://a/first"), avatarViewModel("https://a/second")]
        ]
        let json = section([avatarLockup(image: ["avatarStackViewModel": stack])])
        let video = try #require(try await InnerTubeAPI().parseVideoGroupForTesting(json, title: nil).videos.first)
        #expect(video.channelAvatarURL?.absoluteString == "https://a/first")
    }
}
