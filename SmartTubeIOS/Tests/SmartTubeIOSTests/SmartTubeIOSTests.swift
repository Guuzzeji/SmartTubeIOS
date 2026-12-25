import Foundation
import Testing

@testable import SmartTubeIOSCore

// MARK: - VideoModelTests

@Suite("Video Model")
struct VideoModelTests {

    @Test func formattedDurationMinutesSeconds() {
        let video = Video(id: "test", title: "Test", channelTitle: "Channel", duration: 125)
        #expect(video.formattedDuration == "2:05")
    }

    @Test func formattedDurationWithHours() {
        let video = Video(id: "test", title: "Test", channelTitle: "Channel", duration: 3661)
        #expect(video.formattedDuration == "1:01:01")
    }

    @Test func formattedDurationNil() {
        let video = Video(id: "test", title: "Test", channelTitle: "Channel")
        #expect(video.formattedDuration == "")
    }

    @Test func formattedViewCountThousands() {
        let video = Video(id: "v", title: "T", channelTitle: "C", viewCount: 1_500)
        #expect(video.formattedViewCount == "1.5K views")
    }

    @Test func formattedViewCountMillions() {
        let video = Video(id: "v", title: "T", channelTitle: "C", viewCount: 2_000_000)
        #expect(video.formattedViewCount == "2M views")
    }

    // QA-041: YouTube-style compact counts, no trailing ".0", billions as B.
    @Test(
        arguments: [(Int, String)]([
            (999, "999 views"), (1_000, "1K views"), (1_299, "1.2K views"), (12_345, "12K views"),
            (270_000, "270K views"), (999_999, "999K views"), (1_849_000, "1.8M views"),
            (18_400_000, "18M views"), (184_900_000, "184M views"), (1_849_000_000, "1.8B views"),
        ]))
    func formattedViewCountCompact(count: Int, expected: String) {
        let video = Video(id: "v", title: "T", channelTitle: "C", viewCount: count)
        #expect(video.formattedViewCount == expected)
    }

    // QA-049: related items carry compact ages ("3mo ago"); long forms must keep working.
    @Test(
        arguments: [(String, Int)]([
            ("3mo ago", 7_776_000), ("5d ago", 432_000), ("17y ago", 536_112_000),
            ("3w ago", 1_814_400), ("8h ago", 28_800), ("Streamed 2mo ago", 5_184_000),
            ("2 months ago", 5_184_000), ("5 minutes ago", 300), ("1 year ago", 31_536_000),
        ]))
    func parseRelativeDateCompact(text: String, secondsAgo: Int) async throws {
        let date = try #require(await InnerTubeAPI().parseRelativeDate(text))
        #expect(abs(date.timeIntervalSinceNow + TimeInterval(secondsAgo)) < 60)
    }

    @Test(arguments: ["16M", "1.5M views", "View full playlist", "Updated today"])
    func parseRelativeDateRejectsNonDates(text: String) async {
        #expect(await InnerTubeAPI().parseRelativeDate(text) == nil)
    }

    @Test func highQualityThumbnailURL() {
        let video = Video(id: "dQw4w9WgXcQ", title: "T", channelTitle: "C")
        #expect(video.highQualityThumbnailURL == URL(string: "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg"))
    }

    @Test func videoHashableAndEquatable() {
        let v1 = Video(id: "abc", title: "A", channelTitle: "X")
        let v2 = Video(id: "abc", title: "A", channelTitle: "X")
        let v3 = Video(id: "xyz", title: "B", channelTitle: "Y")
        #expect(v1 == v2)
        #expect(v1 != v3)
    }
}

// MARK: - VideoGroupTests

@Suite("Video Group")
struct VideoGroupTests {

    @Test func defaultSections() {
        let sections = BrowseSection.defaultSections
        #expect(!sections.isEmpty)
        #expect(sections.first?.type == .home)
    }

    @Test func videoGroupAppend() {
        var group = VideoGroup(
            title: "Home",
            videos: [
                Video(id: "1", title: "V1", channelTitle: "C")
            ])
        group.videos.append(Video(id: "2", title: "V2", channelTitle: "C"))
        #expect(group.videos.count == 2)
    }
}

// MARK: - AppSettingsTests

@Suite("App Settings")
struct AppSettingsTests {

    @Test func defaultSettings() {
        let settings = AppSettings()
        #expect(settings.preferredQuality == .auto)
        #expect(settings.playbackSpeed == 1.0)
        #expect(settings.autoplayEnabled)
        #expect(settings.sponsorBlockEnabled)
        #expect(!settings.deArrowEnabled)
        #expect(settings.themeName == .system)
        #expect(settings.perDeviceRecommendationsEnabled == true)
    }

    @Test func settingsEncodeDecode() throws {
        var settings = AppSettings()
        settings.preferredQuality = .q1080
        settings.playbackSpeed = 1.5
        settings.sponsorBlockEnabled = false

        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)

        #expect(decoded.preferredQuality == AppSettings.VideoQuality.q1080)
        #expect(decoded.playbackSpeed == 1.5)
        #expect(!decoded.sponsorBlockEnabled)
    }
}

// MARK: - SponsorSegmentTests

@Suite("Sponsor Segment")
struct SponsorSegmentTests {

    @Test func segmentInRange() {
        let seg = SponsorSegment(start: 30.0, end: 60.0, category: .sponsor)
        #expect(45.0 >= seg.start && 45.0 < seg.end)
        #expect(!(25.0 >= seg.start && 25.0 < seg.end))
    }

    @Test func allCategoryRawValuesUnique() {
        let raws = SponsorSegment.Category.allCases.map { $0.rawValue }
        #expect(Set(raws).count == raws.count)
    }
}

// MARK: - VideoFormatTests

@Suite("Video Format")
struct VideoFormatTests {

    @Test func qualityLabel30fps() {
        let f = VideoFormat(label: "720p", width: 1280, height: 720, fps: 30, mimeType: "video/mp4")
        #expect(f.qualityLabel == "720p")
    }

    @Test func qualityLabel60fps() {
        let f = VideoFormat(label: "1080p60", width: 1920, height: 1080, fps: 60, mimeType: "video/mp4")
        #expect(f.qualityLabel == "1080p60")
    }
}

// MARK: - SubscriptionParsingTests
// Validates that the InnerTubeAPI parser handles the gridVideoRenderer format used
// in the YouTube FEsubscriptions response.

@Suite("Subscription Parsing")
struct SubscriptionParsingTests {

    /// Minimal mock of the `onResponseReceivedActions` structure returned
    /// by a successfully authenticated `POST /browse?browseId=FEsubscriptions` call.
    @Test func gridVideoRendererParsed() async throws {
        let mockSubscriptionsResponse: [String: Any] = [
            "responseContext": ["visitorData": "abc"],
            "trackingParams": "xyz",
            "onResponseReceivedActions": [
                [
                    "appendContinuationItemsAction": [
                        "continuationItems": [
                            [
                                "gridVideoRenderer": [
                                    "videoId": "dQw4w9WgXcQ",
                                    "title": ["runs": [["text": "Rick Astley - Never Gonna Give You Up"]]],
                                    "shortBylineText": [
                                        "runs": [
                                            [
                                                "text": "Rick Astley",
                                                "navigationEndpoint": [
                                                    "browseEndpoint": [
                                                        "browseId": "UCuAXFkgsw1L7xaCfnd5JJOw"
                                                    ]
                                                ],
                                            ]
                                        ]
                                    ],
                                    "thumbnail": [
                                        "thumbnails": [
                                            [
                                                "url": "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg", "width": 480,
                                                "height": 360,
                                            ]
                                        ]
                                    ],
                                    "thumbnailOverlays": [
                                        [
                                            "thumbnailOverlayTimeStatusRenderer": [
                                                "text": ["simpleText": "3:33"],
                                                "style": "DEFAULT",
                                            ]
                                        ]
                                    ],
                                    "viewCountText": ["simpleText": "1,604,532,756 views"],
                                    "navigationEndpoint": ["watchEndpoint": ["videoId": "dQw4w9WgXcQ"]],
                                ]
                            ]
                        ]
                    ]
                ]
            ],
        ]

        let api = InnerTubeAPI()
        let group = try await api.parseVideoGroupForTesting(mockSubscriptionsResponse, title: "Subscriptions")

        #expect(group.videos.count == 1, "Should parse one gridVideoRenderer item")
        let video = try #require(group.videos.first)
        #expect(video.id == "dQw4w9WgXcQ")
        #expect(video.title == "Rick Astley - Never Gonna Give You Up")
        #expect(video.channelTitle == "Rick Astley")
        #expect(video.channelId == "UCuAXFkgsw1L7xaCfnd5JJOw")
        #expect(video.duration == 213)  // 3m 33s
    }

    @Test func videoRendererStillParsed() async throws {
        let mockHomeResponse: [String: Any] = [
            "contents": [
                "twoColumnBrowseResultsRenderer": [
                    "tabs": [
                        [
                            "tabRenderer": [
                                "content": [
                                    "richGridRenderer": [
                                        "contents": [
                                            [
                                                "richItemRenderer": [
                                                    "content": [
                                                        "videoRenderer": [
                                                            "videoId": "abc123",
                                                            "title": ["runs": [["text": "Test Video"]]],
                                                            "ownerText": ["runs": [["text": "Test Channel"]]],
                                                            "thumbnail": [
                                                                "thumbnails": [
                                                                    [
                                                                        "url":
                                                                            "https://i.ytimg.com/vi/abc123/hqdefault.jpg"
                                                                    ]
                                                                ]
                                                            ],
                                                            "lengthText": ["simpleText": "10:00"],
                                                        ]
                                                    ]
                                                ]
                                            ]
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]

        let api = InnerTubeAPI()
        let group = try await api.parseVideoGroupForTesting(mockHomeResponse, title: "Home")
        #expect(group.videos.count == 1, "richItemRenderer->videoRenderer should still parse")
        let video = try #require(group.videos.first)
        #expect(video.id == "abc123")
        #expect(video.duration == 600)  // 10:00 = 600s
    }

    /// Reproduces the real authenticated TVHTML5 `FEsubscriptions` response structure
    /// (captured from a live account with 636 subscriptions): the tileRenderers live
    /// inside an extra tvSecondaryNavRenderer/tvSecondaryNavSectionRenderer "tabs" layer
    /// (one tab per subscribed channel) not present in simpler home/history responses:
    ///   contents.tvBrowseRenderer.content.tvSecondaryNavRenderer.sections[].tvSecondaryNavSectionRenderer.tabs[]
    ///     .tabRenderer.content.tvSurfaceContentRenderer.content.sectionListRenderer.contents[]
    ///       .shelfRenderer.content.horizontalListRenderer.items[].tileRenderer
    /// Reaching the tileRenderer requires more recursion depth than the simpler structures.
    @Test func tvHTML5SubscriptionsTabWrapperParsed() async throws {
        let mockSubscriptionsResponse: [String: Any] = [
            "contents": [
                "tvBrowseRenderer": [
                    "content": [
                        "tvSecondaryNavRenderer": [
                            "sections": [
                                [
                                    "tvSecondaryNavSectionRenderer": [
                                        "tabs": [
                                            [
                                                "tabRenderer": [
                                                    "content": [
                                                        "tvSurfaceContentRenderer": [
                                                            "content": [
                                                                "sectionListRenderer": [
                                                                    "contents": [
                                                                        [
                                                                            "shelfRenderer": [
                                                                                "content": [
                                                                                    "horizontalListRenderer": [
                                                                                        "items": [
                                                                                            [
                                                                                                "tileRenderer": [
                                                                                                    "contentType":
                                                                                                        "TILE_CONTENT_TYPE_VIDEO",
                                                                                                    "contentId":
                                                                                                        "A8ig2UPjOXQ",
                                                                                                    "onSelectCommand": [
                                                                                                        "watchEndpoint":
                                                                                                            [
                                                                                                                "videoId":
                                                                                                                    "A8ig2UPjOXQ"
                                                                                                            ]
                                                                                                    ],
                                                                                                    "metadata": [
                                                                                                        "tileMetadataRenderer":
                                                                                                            [
                                                                                                                "title":
                                                                                                                    [
                                                                                                                        "simpleText":
                                                                                                                            "Oh no, it's an eBrain"
                                                                                                                    ],
                                                                                                                "lines":
                                                                                                                    [
                                                                                                                        [
                                                                                                                            "lineRenderer":
                                                                                                                                [
                                                                                                                                    "items":
                                                                                                                                        [
                                                                                                                                            [
                                                                                                                                                "lineItemRenderer":
                                                                                                                                                    [
                                                                                                                                                        "text":
                                                                                                                                                            [
                                                                                                                                                                "runs":
                                                                                                                                                                    [
                                                                                                                                                                        [
                                                                                                                                                                            "text":
                                                                                                                                                                                "Action Retro"
                                                                                                                                                                        ]
                                                                                                                                                                    ]
                                                                                                                                                            ]
                                                                                                                                                    ]
                                                                                                                                            ]
                                                                                                                                        ]
                                                                                                                                ]
                                                                                                                        ]
                                                                                                                    ],
                                                                                                            ]
                                                                                                    ],
                                                                                                    "header": [
                                                                                                        "tileHeaderRenderer":
                                                                                                            [
                                                                                                                "thumbnail":
                                                                                                                    [
                                                                                                                        "thumbnails":
                                                                                                                            [
                                                                                                                                [
                                                                                                                                    "url":
                                                                                                                                        "https://i.ytimg.com/vi/A8ig2UPjOXQ/hqdefault.jpg",
                                                                                                                                    "width":
                                                                                                                                        480,
                                                                                                                                    "height":
                                                                                                                                        360,
                                                                                                                                ]
                                                                                                                            ]
                                                                                                                    ],
                                                                                                                "thumbnailOverlays":
                                                                                                                    [
                                                                                                                        [
                                                                                                                            "thumbnailOverlayTimeStatusRenderer":
                                                                                                                                [
                                                                                                                                    "text":
                                                                                                                                        [
                                                                                                                                            "simpleText":
                                                                                                                                                "24:31"
                                                                                                                                        ],
                                                                                                                                    "style":
                                                                                                                                        "DEFAULT",
                                                                                                                                ]
                                                                                                                        ]
                                                                                                                    ],
                                                                                                            ]
                                                                                                    ],
                                                                                                    "onLongPressCommand":
                                                                                                        [
                                                                                                            "showMenuCommand":
                                                                                                                [
                                                                                                                    "subtitle":
                                                                                                                        [
                                                                                                                            "simpleText":
                                                                                                                                "Action Retro • @ActionRetro"
                                                                                                                        ]
                                                                                                                ]
                                                                                                        ],
                                                                                                ]
                                                                                            ]
                                                                                        ]
                                                                                    ]
                                                                                ]
                                                                            ]
                                                                        ]
                                                                    ]
                                                                ]
                                                            ]
                                                        ]
                                                    ]
                                                ]
                                            ]
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]

        let api = InnerTubeAPI()
        let group = try await api.parseVideoGroupForTesting(mockSubscriptionsResponse, title: "Subscriptions")

        #expect(group.videos.count == 1, "Should reach tileRenderer through the real FEsubscriptions tab wrapper chain")
        let video = try #require(group.videos.first)
        #expect(video.id == "A8ig2UPjOXQ")
        #expect(video.title == "Oh no, it's an eBrain")
        #expect(video.channelTitle == "Action Retro")
        #expect(video.channelId == "@ActionRetro")
        #expect(video.duration == 1471)  // 24:31
    }
}

// MARK: - HistoryParsingTests
// Reproduces the "history shows only shorts" bug:
// TVHTML5 FEhistory tileRenderers can use either
//   onSelectCommand.watchEndpoint.videoId  (classic path)
//   onSelectCommand.innertubeCommand.watchEndpoint.videoId  (newer TV variant)
//   navigationEndpoint.watchEndpoint.videoId  (another TVHTML5 variant)
// Previously only the classic path was tried, causing all regular-video tiles
// to be silently dropped.

@Suite("History Parsing")
struct HistoryParsingTests {

    // Mock that mirrors the classic TVHTML5 tileRenderer path
    // (onSelectCommand → watchEndpoint → videoId).
    @Test func tileRendererClassicPath() async throws {
        let mockResponse = makeTileResponse(videoId: "classic1", useInnertubeWrapper: false, useNavigation: false)
        let api = InnerTubeAPI()
        let group = try await api.parseVideoGroupForTesting(mockResponse, title: "History")
        #expect(group.videos.count == 1, "Classic onSelectCommand.watchEndpoint path should parse")
        let video = try #require(group.videos.first)
        #expect(video.id == "classic1")
        #expect(!video.isShort)
    }

    // Mock that mirrors the newer TVHTML5 variant where watchEndpoint is nested
    // under onSelectCommand → innertubeCommand → watchEndpoint → videoId.
    @Test func tileRendererInnertubeCommandPath() async throws {
        let mockResponse = makeTileResponse(videoId: "inner1", useInnertubeWrapper: true, useNavigation: false)
        let api = InnerTubeAPI()
        let group = try await api.parseVideoGroupForTesting(mockResponse, title: "History")
        #expect(group.videos.count == 1, "innertubeCommand-wrapped watchEndpoint path should parse")
        let video = try #require(group.videos.first)
        #expect(video.id == "inner1")
        #expect(!video.isShort)
    }

    // Mock that mirrors the TVHTML5 variant using navigationEndpoint instead of onSelectCommand.
    @Test func tileRendererNavigationEndpointPath() async throws {
        let mockResponse = makeTileResponse(videoId: "nav1", useInnertubeWrapper: false, useNavigation: true)
        let api = InnerTubeAPI()
        let group = try await api.parseVideoGroupForTesting(mockResponse, title: "History")
        #expect(group.videos.count == 1, "navigationEndpoint.watchEndpoint path should parse")
        let video = try #require(group.videos.first)
        #expect(video.id == "nav1")
        #expect(!video.isShort)
    }

    // Reproduces the confirmed live-API path: tileRenderer carries videoId in tile.contentId
    // and onSelectCommand uses commandExecutorCommand (no watchEndpoint anywhere).
    // Shape confirmed by live fetchHistory log on 2026-04-03.
    @Test func tileRendererContentIdPath() async throws {
        let tileRenderer: [String: Any] = [
            "contentType": "TILE_CONTENT_TYPE_VIDEO",
            "contentId": "RoLKhzJG3nc",
            "style": "TILE_STYLE_YTLR_DEFAULT",
            "onSelectCommand": [
                "clickTrackingParams": "abc",
                "commandExecutorCommand": ["commands": []],  // no watchEndpoint
            ],
            "metadata": [
                "tileMetadataRenderer": [
                    "title": ["simpleText": "Test via contentId"]
                ]
            ],
        ]
        let mockResponse: [String: Any] = [
            "contents": [
                "tvBrowseRenderer": [
                    "content": [
                        "tvSurfaceContentRenderer": [
                            "content": [
                                "gridRenderer": [
                                    "items": [["tileRenderer": tileRenderer]]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let api = InnerTubeAPI()
        let group = try await api.parseVideoGroupForTesting(mockResponse, title: "History")
        #expect(group.videos.count == 1, "tileRenderer.contentId path should parse")
        let video = try #require(group.videos.first)
        #expect(video.id == "RoLKhzJG3nc")
        #expect(!video.isShort)
    }
}

// MARK: - Shorts Filtering Tests

@Suite("Shorts Filtering")
struct ShortsFilteringTests {

    // The app shows normal videos only: Shorts renderers (reelShelfRenderer, reelItemRenderer,
    // shortsLockupViewModel) yield nothing, and a mixed response keeps the normal video.
    @Test func shortsRenderersYieldNoVideos() async throws {
        // Fresh dictionaries per call: [String: Any] is not Sendable, so each one is
        // handed to the actor exactly once.
        func shortsShelf() -> [String: Any] {
            [
                "reelShelfRenderer": [
                    "title": ["simpleText": "Shorts"],
                    "items": [
                        ["reelItemRenderer": ["videoId": "short1", "headline": ["simpleText": "A Short"]]],
                        [
                            "shortsLockupViewModel": [
                                "onTap": ["innertubeCommand": ["reelWatchEndpoint": ["videoId": "short2"]]]
                            ]
                        ],
                    ],
                ]
            ]
        }
        let tile: [String: Any] = [
            "tileRenderer": [
                "contentType": "TILE_CONTENT_TYPE_VIDEO",
                "onSelectCommand": ["watchEndpoint": ["videoId": "regular1"]],
                "metadata": ["tileMetadataRenderer": ["title": ["simpleText": "A Regular Video"]]],
            ]
        ]
        let api = InnerTubeAPI()

        let flat = try await api.parseVideoGroupForTesting(["contents": [shortsShelf()]], title: "Search")
        #expect(flat.videos.isEmpty)
        let rows = await api.parseVideoGroupRowsForTesting(["contents": [shortsShelf()]])
        #expect(rows.flatMap(\.videos).isEmpty)

        let mixed = try await api.parseVideoGroupForTesting(["contents": [shortsShelf(), tile]], title: "History")
        #expect(mixed.videos.map(\.id) == ["regular1"])
    }
}

// MARK: - Helpers

// MARK: - TimeFormattingTests

@Suite("Time Formatting")
struct TimeFormattingTests {

    @Test("Zero seconds formats as 0:00")
    func zeroSeconds() {
        #expect(formatDuration(0) == "0:00")
    }

    @Test("Negative value is clamped to 0:00")
    func negativeClampedToZero() {
        #expect(formatDuration(-10) == "0:00")
    }

    @Test("Exactly one minute formats as 1:00")
    func exactlyOneMinute() {
        #expect(formatDuration(60) == "1:00")
    }

    @Test("59 minutes 59 seconds has no hours component")
    func hoursThreshold() {
        #expect(formatDuration(3599) == "59:59")
    }

    @Test("Exactly one hour shows H:MM:SS")
    func exactlyOneHour() {
        #expect(formatDuration(3600) == "1:00:00")
    }

    @Test("Large value 23:59:59 formats correctly")
    func largeValue() {
        #expect(formatDuration(86399) == "23:59:59")
    }

    @Test("Single digit seconds are zero-padded")
    func singleDigitSecondsPadded() {
        #expect(formatDuration(65) == "1:05")
    }

    @Test("Single digit minutes in hour format are zero-padded")
    func singleDigitMinuteInHourFormat() {
        #expect(formatDuration(3661) == "1:01:01")
    }
}

// MARK: - AudioTrackTests

@Suite("Audio Track")
struct AudioTrackTests {

    @Test("Init preserves all fields")
    func initPreservesFields() {
        let track = AudioTrack(id: "en", name: "English", languageCode: "en", isOriginal: true)
        #expect(track.id == "en")
        #expect(track.name == "English")
        #expect(track.languageCode == "en")
        #expect(track.isOriginal == true)
    }

    @Test("Tracks with same values are equal")
    func equalTracksAreEqual() {
        let a = AudioTrack(id: "en", name: "English", languageCode: "en", isOriginal: true)
        let b = AudioTrack(id: "en", name: "English", languageCode: "en", isOriginal: true)
        #expect(a == b)
    }

    @Test("Tracks with different id are not equal")
    func differentIdNotEqual() {
        let a = AudioTrack(id: "en", name: "English", languageCode: "en", isOriginal: true)
        let b = AudioTrack(id: "es", name: "Spanish", languageCode: "es", isOriginal: false)
        #expect(a != b)
    }

    @Test("AudioTrack can be inserted into a Set")
    func canBeStoredInSet() {
        let a = AudioTrack(id: "en", name: "English", languageCode: "en", isOriginal: true)
        let b = AudioTrack(id: "es", name: "Spanish", languageCode: "es", isOriginal: false)
        let set: Set<AudioTrack> = [a, b, a]
        #expect(set.count == 2)
    }

    @Test("Non-original track stores isOriginal false")
    func nonOriginalTrack() {
        let track = AudioTrack(id: "fr", name: "French", languageCode: "fr", isOriginal: false)
        #expect(!track.isOriginal)
    }
}

// MARK: - InnerTubeAPI Parsing Gap Tests

@Suite("InnerTube API Parsing Gaps")
struct InnerTubeAPIParsingGapsTests {

    // MARK: - WEB topic channels

    private func lockup(_ id: String) -> [String: Any] {
        [
            "richItemRenderer": [
                "content": [
                    "lockupViewModel": [
                        "contentType": "LOCKUP_CONTENT_TYPE_VIDEO",
                        "rendererContext": [
                            "commandContext": ["onTap": ["innertubeCommand": ["watchEndpoint": ["videoId": id]]]]
                        ],
                        "metadata": ["lockupMetadataViewModel": ["title": ["content": "Video \(id)"]]],
                        "contentImage": [
                            "thumbnailViewModel": [
                                "overlays": [
                                    [
                                        "thumbnailBottomOverlayViewModel": [
                                            "badges": [["thumbnailBadgeViewModel": ["text": "3:51"]]]
                                        ]
                                    ]
                                ]
                            ]
                        ],
                    ]
                ]
            ]
        ]
    }

    @Test("Topic channel: richGridRenderer next to sectionListRenderer is still walked")
    func topicChannelRichGridBesideSectionList() async throws {
        // Mirrors the Music topic channel: tabs → tabRenderer → content holds both renderers.
        let shelf: [String: Any] = [
            "richSectionRenderer": ["content": ["richShelfRenderer": ["contents": [lockup("musicVid001")]]]]
        ]
        let json: [String: Any] = [
            "contents": [
                "twoColumnBrowseResultsRenderer": [
                    "tabs": [
                        [
                            "tabRenderer": [
                                "content": [
                                    "sectionListRenderer": ["contents": [[String: Any]]()],
                                    "richGridRenderer": ["contents": [shelf]],
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let group = try await InnerTubeAPI().parseVideoGroupForTesting(json, title: "Music")
        #expect(group.videos.map(\.id) == ["musicVid001"])
        #expect(group.videos.first?.duration == 231)
    }

    @Test("Channel banner: the 6:1 crop becomes the full 16:9 banner")
    func fullBannerURL() {
        let cropped = "https://yt3.googleusercontent.com/abc=w2560-fcrop64=1,00005a57ffffa5a8-k-c0xffffffff-no-nd-rj"
        #expect(
            InnerTubeAPI.fullBannerURL(cropped)?.absoluteString
                == "https://yt3.googleusercontent.com/abc=w1440-k-c0xffffffff-no-nd-rj")
        #expect(InnerTubeAPI.fullBannerURL("https://example.com/b.jpg")?.absoluteString == "https://example.com/b.jpg")
    }

    @Test("Channel page lockup: the only metadata row is stats, not a channel name")
    func channelPageLockupStatsRow() async throws {
        let json: [String: Any] = [
            "contents": [
                "richItemRenderer": [
                    "content": [
                        "lockupViewModel": [
                            "contentType": "LOCKUP_CONTENT_TYPE_VIDEO",
                            "rendererContext": [
                                "commandContext": [
                                    "onTap": ["innertubeCommand": ["watchEndpoint": ["videoId": "chanVid0001"]]]
                                ]
                            ],
                            "metadata": [
                                "lockupMetadataViewModel": [
                                    "title": ["content": "A video"],
                                    "metadata": [
                                        "contentMetadataViewModel": [
                                            "metadataRows": [
                                                [
                                                    "metadataParts": [
                                                        ["text": ["content": "2.2M views"]],
                                                        ["text": ["content": "1 day ago"]],
                                                    ]
                                                ]
                                            ]
                                        ]
                                    ],
                                ]
                            ],
                        ]
                    ]
                ]
            ]
        ]
        let video = try #require(try await InnerTubeAPI().parseVideoGroupForTesting(json, title: "Videos").videos.first)
        #expect(video.channelTitle.isEmpty)
        #expect(video.viewCount == 2_200_000)
        #expect(video.publishedAt != nil)
    }

    @Test("Topic channel: videoCardRenderer (Gaming) parses as a video")
    func topicChannelVideoCardRenderer() async throws {
        let json: [String: Any] = [
            "contents": [
                "videoCardRenderer": [
                    "videoId": "gamingVid01",
                    "title": ["runs": [["text": "A game"]]],
                    "lengthText": ["simpleText": "12:34"],
                    "bylineText": ["runs": [["text": "Gamer Robot"]]],
                    "metadataText": ["simpleText": "4.9M views · 15 hours ago"],
                ]
            ]
        ]
        let group = try await InnerTubeAPI().parseVideoGroupForTesting(json, title: "Gaming")
        let video = try #require(group.videos.first)
        #expect(video.id == "gamingVid01")
        #expect(video.channelTitle == "Gamer Robot")
        #expect(video.viewCount == 4_900_000)
        #expect(video.publishedAt != nil)
    }

    /// QA-028: the Gaming topic channel serves a Short as a plain videoCardRenderer with a
    /// watchEndpoint, a 16:9 thumbnail and DEFAULT overlay style; only the thumbnail's `sqp`
    /// says the source is 718x1280. Shapes copied from the live _SZeMeVJtdQ / CEJm5_Rj8VY cards.
    @Test("Topic channel: videoCardRenderer with a portrait source in its thumbnail sqp is dropped as a Short")
    func topicChannelVideoCardShortDropped() async throws {
        func card(_ id: String, _ length: String, _ sqp: String) -> [String: Any] {
            [
                "videoCardRenderer": [
                    "videoId": id,
                    "title": ["runs": [["text": id]]],
                    "lengthText": ["simpleText": length],
                    "navigationEndpoint": ["watchEndpoint": ["videoId": id]],
                    "thumbnail": [
                        "thumbnails": [
                            [
                                "url": "https://i.ytimg.com/vi/\(id)/hqdefault.jpg?sqp=\(sqp)&rs=AOn4CL",
                                "width": 336, "height": 188,
                            ]
                        ]
                    ],
                    "thumbnailOverlays": [
                        ["thumbnailOverlayTimeStatusRenderer": ["text": ["simpleText": length], "style": "DEFAULT"]]
                    ],
                ]
            ]
        }
        let json: [String: Any] = [
            "contents": [
                card(
                    "_SZeMeVJtdQ", "0:16",
                    "-oaymwE9CNACELwBSFryq4qpAy8IARUAAAAAGAElAADIQj0AgKJDeAHwAQH4Ac4FgAKACooCDAgAEAEYJyBdKHIwDw=="),
                card("CEJm5_Rj8VY", "0:48", "-oaymwEjCNACELwBSFryq4qpAxUIARUAAAAAGAElAADIQj0AgKJDeAE="),
            ]
        ]
        let group = try await InnerTubeAPI().parseVideoGroupForTesting(json, title: "Gaming")
        #expect(group.videos.map(\.id) == ["CEJm5_Rj8VY"])
    }

    // MARK: - Shorts tagging

    @Test("tileRenderer with TILE_STYLE_YTLR_SHORTS style is detected as a Short and dropped")
    func tileRendererShortsTagged() async throws {
        let mockResponse: [String: Any] = [
            "contents": [
                "sectionListRenderer": [
                    "contents": [
                        [
                            "itemSectionRenderer": [
                                "contents": [
                                    [
                                        "tileRenderer": [
                                            "contentType": "TILE_CONTENT_TYPE_VIDEO",
                                            "style": "TILE_STYLE_YTLR_SHORTS",
                                            "contentId": "short1234567",
                                            "metadata": [
                                                "tileMetadataRenderer": [
                                                    "title": ["simpleText": "A Short"]
                                                ]
                                            ],
                                            "onSelectCommand": [
                                                "watchEndpoint": ["videoId": "short1234567"]
                                            ],
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let api = InnerTubeAPI()
        let group = try await api.parseVideoGroupForTesting(mockResponse, title: "History")
        #expect(group.videos.isEmpty, "TILE_STYLE_YTLR_SHORTS tile must be detected as a Short and dropped")
    }

    @Test("tileRenderer with reelWatchEndpoint on onSelectCommand is detected as a Short and dropped")
    func tileRendererReelWatchEndpointTaggedShort() async throws {
        // TVHTML5 subscriptions feed: Shorts tiles carry reelWatchEndpoint instead of
        // TILE_STYLE_YTLR_SHORTS style or overlay SHORTS style.
        let mockResponse: [String: Any] = [
            "contents": [
                "sectionListRenderer": [
                    "contents": [
                        [
                            "itemSectionRenderer": [
                                "contents": [
                                    [
                                        "tileRenderer": [
                                            "contentType": "TILE_CONTENT_TYPE_VIDEO",
                                            "contentId": "reelShort1234",
                                            "metadata": [
                                                "tileMetadataRenderer": [
                                                    "title": ["simpleText": "A Reel Short"]
                                                ]
                                            ],
                                            "onSelectCommand": [
                                                "reelWatchEndpoint": ["videoId": "reelShort1234"]
                                            ],
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let api = InnerTubeAPI()
        let group = try await api.parseVideoGroupForTesting(mockResponse, title: "Subscriptions")
        #expect(group.videos.isEmpty, "tileRenderer with reelWatchEndpoint must be detected as a Short and dropped")
    }

    @Test(
        "tileRenderer with reelWatchEndpoint nested under navigationEndpoint.innertubeCommand is detected as a Short and dropped"
    )
    func tileRendererNavEndpointInnertubeCommandReelEndpointTaggedShort() async throws {
        // Some TV-client subs tiles carry the reelWatchEndpoint inside
        // navigationEndpoint.innertubeCommand rather than directly on navigationEndpoint.
        let mockResponse: [String: Any] = [
            "contents": [
                "sectionListRenderer": [
                    "contents": [
                        [
                            "itemSectionRenderer": [
                                "contents": [
                                    [
                                        "tileRenderer": [
                                            "contentType": "TILE_CONTENT_TYPE_VIDEO",
                                            "contentId": "navInnerShort1",
                                            "metadata": [
                                                "tileMetadataRenderer": [
                                                    "title": ["simpleText": "Nav Inner Short"]
                                                ]
                                            ],
                                            "navigationEndpoint": [
                                                "innertubeCommand": [
                                                    "reelWatchEndpoint": ["videoId": "navInnerShort1"]
                                                ]
                                            ],
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let api = InnerTubeAPI()
        let group = try await api.parseVideoGroupForTesting(mockResponse, title: "Subscriptions")
        #expect(
            group.videos.isEmpty,
            "tileRenderer with navigationEndpoint.innertubeCommand.reelWatchEndpoint must be detected as a Short and dropped"
        )
    }

    @Test("videoRenderer with reelWatchEndpoint is detected as a Short and dropped")
    func videoRendererReelEndpointTaggedShort() async throws {
        let mockResponse: [String: Any] = [
            "contents": [
                "twoColumnBrowseResultsRenderer": [
                    "tabs": [
                        [
                            "tabRenderer": [
                                "content": [
                                    "richGridRenderer": [
                                        "contents": [
                                            [
                                                "richItemRenderer": [
                                                    "content": [
                                                        "videoRenderer": [
                                                            "videoId": "short1234567",
                                                            "title": ["runs": [["text": "A Short Video"]]],
                                                            "ownerText": ["runs": [["text": "Channel"]]],
                                                            "thumbnail": [
                                                                "thumbnails": [
                                                                    [
                                                                        "url":
                                                                            "https://i.ytimg.com/vi/short1234567/hqdefault.jpg"
                                                                    ]
                                                                ]
                                                            ],
                                                            "navigationEndpoint": [
                                                                "reelWatchEndpoint": ["videoId": "short1234567"]
                                                            ],
                                                        ]
                                                    ]
                                                ]
                                            ]
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let api = InnerTubeAPI()
        let group = try await api.parseVideoGroupForTesting(mockResponse, title: "Home")
        #expect(group.videos.isEmpty, "videoRenderer with reelWatchEndpoint must be detected as a Short and dropped")
    }

    @Test("videoRenderer with thumbnailOverlayTimeStatusRenderer SHORTS style is detected as a Short and dropped")
    func videoRendererShortsOverlayStyleTaggedShort() async throws {
        // Subscriptions feed omits reelWatchEndpoint; uses thumbnailOverlayTimeStatusRenderer.style == "SHORTS"
        let mockResponse: [String: Any] = [
            "contents": [
                "sectionListRenderer": [
                    "contents": [
                        [
                            "itemSectionRenderer": [
                                "contents": [
                                    [
                                        "shelfRenderer": [
                                            "content": [
                                                "horizontalListRenderer": [
                                                    "items": [
                                                        [
                                                            "gridVideoRenderer": [
                                                                "videoId": "subsShort123",
                                                                "title": ["runs": [["text": "A Subs Short"]]],
                                                                "shortBylineText": ["runs": [["text": "Fly-N"]]],
                                                                "thumbnail": [
                                                                    "thumbnails": [
                                                                        [
                                                                            "url":
                                                                                "https://i.ytimg.com/vi/subsShort123/hqdefault.jpg"
                                                                        ]
                                                                    ]
                                                                ],
                                                                "navigationEndpoint": [
                                                                    "watchEndpoint": ["videoId": "subsShort123"]
                                                                ],
                                                                "thumbnailOverlays": [
                                                                    [
                                                                        "thumbnailOverlayTimeStatusRenderer": [
                                                                            "text": ["simpleText": "0:22"],
                                                                            "style": "SHORTS",
                                                                        ]
                                                                    ]
                                                                ],
                                                            ]
                                                        ]
                                                    ]
                                                ]
                                            ]
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let api = InnerTubeAPI()
        let group = try await api.parseVideoGroupForTesting(mockResponse, title: "Subscriptions")
        #expect(
            group.videos.isEmpty,
            "videoRenderer with thumbnailOverlayTimeStatusRenderer.style == SHORTS must be detected as a Short even without reelWatchEndpoint"
        )
    }

    @Test("videoRenderer with SHORTS overlay but duration > 180 s is NOT tagged isShort")
    func videoRendererShortsOverlayLongDurationNotShort() async throws {
        // Regression for vkUokV3Xwp8: a regular video in a Shorts-adjacent shelf carries the
        // SHORTS overlay style but has a duration > 180 s — must NOT be classified as a Short.
        let mockResponse: [String: Any] = [
            "contents": [
                "sectionListRenderer": [
                    "contents": [
                        [
                            "itemSectionRenderer": [
                                "contents": [
                                    [
                                        "shelfRenderer": [
                                            "content": [
                                                "horizontalListRenderer": [
                                                    "items": [
                                                        [
                                                            "gridVideoRenderer": [
                                                                "videoId": "longVideoFalseShort",
                                                                "title": [
                                                                    "runs": [["text": "A 10-minute regular video"]]
                                                                ],
                                                                "shortBylineText": ["runs": [["text": "Channel"]]],
                                                                "thumbnail": [
                                                                    "thumbnails": [
                                                                        [
                                                                            "url":
                                                                                "https://i.ytimg.com/vi/longVideoFalseShort/hqdefault.jpg"
                                                                        ]
                                                                    ]
                                                                ],
                                                                "navigationEndpoint": [
                                                                    "watchEndpoint": ["videoId": "longVideoFalseShort"]
                                                                ],
                                                                "lengthText": ["simpleText": "10:15"],
                                                                "thumbnailOverlays": [
                                                                    [
                                                                        "thumbnailOverlayTimeStatusRenderer": [
                                                                            "text": ["simpleText": "10:15"],
                                                                            "style": "SHORTS",
                                                                        ]
                                                                    ]
                                                                ],
                                                            ]
                                                        ]
                                                    ]
                                                ]
                                            ]
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let api = InnerTubeAPI()
        let group = try await api.parseVideoGroupForTesting(mockResponse, title: "Feed")
        let video = try #require(group.videos.first)
        #expect(video.id == "longVideoFalseShort")
        #expect(
            !video.isShort,
            "videoRenderer with SHORTS overlay but duration 10:15 (615 s) must NOT be tagged isShort = true")
    }

    @Test("videoRenderer with SHORTS overlay at exactly 180 s boundary is detected as a Short and dropped")
    func videoRendererShortsOverlayBoundaryDurationIsShort() async throws {
        // Boundary: exactly 180 s with SHORTS overlay → must be classified as a Short.
        let mockResponse: [String: Any] = [
            "contents": [
                "sectionListRenderer": [
                    "contents": [
                        [
                            "itemSectionRenderer": [
                                "contents": [
                                    [
                                        "shelfRenderer": [
                                            "content": [
                                                "horizontalListRenderer": [
                                                    "items": [
                                                        [
                                                            "gridVideoRenderer": [
                                                                "videoId": "boundaryShort180",
                                                                "title": ["runs": [["text": "Exactly 3-minute short"]]],
                                                                "shortBylineText": ["runs": [["text": "Creator"]]],
                                                                "thumbnail": [
                                                                    "thumbnails": [
                                                                        [
                                                                            "url":
                                                                                "https://i.ytimg.com/vi/boundaryShort180/hqdefault.jpg"
                                                                        ]
                                                                    ]
                                                                ],
                                                                "navigationEndpoint": [
                                                                    "watchEndpoint": ["videoId": "boundaryShort180"]
                                                                ],
                                                                "lengthText": ["simpleText": "3:00"],
                                                                "thumbnailOverlays": [
                                                                    [
                                                                        "thumbnailOverlayTimeStatusRenderer": [
                                                                            "text": ["simpleText": "3:00"],
                                                                            "style": "SHORTS",
                                                                        ]
                                                                    ]
                                                                ],
                                                            ]
                                                        ]
                                                    ]
                                                ]
                                            ]
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let api = InnerTubeAPI()
        let group = try await api.parseVideoGroupForTesting(mockResponse, title: "Feed")
        #expect(
            group.videos.isEmpty,
            "videoRenderer with SHORTS overlay and duration exactly 3:00 (180 s) must be detected as a Short and dropped"
        )
    }

    @Test("Empty JSON response produces an empty VideoGroup")
    func emptyContentsReturnsEmptyGroup() async throws {
        let api = InnerTubeAPI()
        let group = try await api.parseVideoGroupForTesting([:], title: nil)
        #expect(group.videos.isEmpty)
    }

    // MARK: - Multiple items

    @Test("Three richItemRenderer entries all produce three Videos")
    func multipleRichItemRenderersAllParsed() async throws {
        func makeItem(_ videoId: String) -> [String: Any] {
            [
                "richItemRenderer": [
                    "content": [
                        "videoRenderer": [
                            "videoId": videoId,
                            "title": ["runs": [["text": "Video \(videoId)"]]],
                            "ownerText": ["runs": [["text": "Channel"]]],
                            "thumbnail": [
                                "thumbnails": [
                                    ["url": "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg"]
                                ]
                            ],
                            "navigationEndpoint": ["watchEndpoint": ["videoId": videoId]],
                        ]
                    ]
                ]
            ]
        }
        let mockResponse: [String: Any] = [
            "contents": [
                "twoColumnBrowseResultsRenderer": [
                    "tabs": [
                        [
                            "tabRenderer": [
                                "content": [
                                    "richGridRenderer": [
                                        "contents": [
                                            makeItem("video1_AAAAA"),
                                            makeItem("video2_BBBBB"),
                                            makeItem("video3_CCCCC"),
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let api = InnerTubeAPI()
        let group = try await api.parseVideoGroupForTesting(mockResponse, title: "Home")
        #expect(group.videos.count == 3, "All three richItemRenderer items should be parsed")
        let ids = Set(group.videos.map { $0.id })
        #expect(ids.contains("video1_AAAAA"))
        #expect(ids.contains("video2_BBBBB"))
        #expect(ids.contains("video3_CCCCC"))
    }

    @Test("richItemRenderer wrapping reelItemRenderer is detected as a Short and dropped")
    func richItemRendererWithReelEndpointIsShort() async throws {
        let mockResponse: [String: Any] = [
            "contents": [
                "twoColumnBrowseResultsRenderer": [
                    "tabs": [
                        [
                            "tabRenderer": [
                                "content": [
                                    "richGridRenderer": [
                                        "contents": [
                                            [
                                                "richItemRenderer": [
                                                    "content": [
                                                        "reelItemRenderer": [
                                                            "videoId": "reel1234567",
                                                            "headline": ["simpleText": "My Short"],
                                                        ]
                                                    ]
                                                ]
                                            ]
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let api = InnerTubeAPI()
        let group = try await api.parseVideoGroupForTesting(mockResponse, title: "Home")
        #expect(
            group.videos.isEmpty, "richItemRenderer wrapping reelItemRenderer must be detected as a Short and dropped")
    }

    // MARK: - Continuation / nextPageToken

    @Test("continuationItemRenderer token is extracted as nextPageToken")
    func nextPageTokenExtracted() async throws {
        let mockResponse: [String: Any] = [
            "contents": [
                "twoColumnBrowseResultsRenderer": [
                    "tabs": [
                        [
                            "tabRenderer": [
                                "content": [
                                    "richGridRenderer": [
                                        "contents": [
                                            [
                                                "richItemRenderer": [
                                                    "content": [
                                                        "videoRenderer": [
                                                            "videoId": "video1_AAAAA",
                                                            "title": ["runs": [["text": "Test"]]],
                                                            "ownerText": ["runs": [["text": "Ch"]]],
                                                            "thumbnail": [
                                                                "thumbnails": [
                                                                    [
                                                                        "url":
                                                                            "https://i.ytimg.com/vi/video1_AAAAA/hqdefault.jpg"
                                                                    ]
                                                                ]
                                                            ],
                                                            "navigationEndpoint": [
                                                                "watchEndpoint": ["videoId": "video1_AAAAA"]
                                                            ],
                                                        ]
                                                    ]
                                                ]
                                            ],
                                            [
                                                "continuationItemRenderer": [
                                                    "continuationEndpoint": [
                                                        "continuationCommand": [
                                                            "token": "CONTINUATION_TOKEN_XYZ"
                                                        ]
                                                    ]
                                                ]
                                            ],
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let api = InnerTubeAPI()
        let group = try await api.parseVideoGroupForTesting(mockResponse, title: "Home")
        #expect(group.nextPageToken == "CONTINUATION_TOKEN_XYZ")
    }
}

// MARK: - Private helpers

private func makeTileResponse(
    videoId: String,
    useInnertubeWrapper: Bool,
    useNavigation: Bool
) -> [String: Any] {
    let onSelectCommand: [String: Any]
    if useInnertubeWrapper {
        onSelectCommand = ["innertubeCommand": ["watchEndpoint": ["videoId": videoId]]]
    } else if !useNavigation {
        onSelectCommand = ["watchEndpoint": ["videoId": videoId]]
    } else {
        onSelectCommand = [:]
    }

    var tileRenderer: [String: Any] = [
        "contentType": "TILE_CONTENT_TYPE_VIDEO",
        "onSelectCommand": onSelectCommand,
        "metadata": ["tileMetadataRenderer": ["title": ["simpleText": "Test Video"]]],
    ]
    if useNavigation {
        tileRenderer["navigationEndpoint"] = ["watchEndpoint": ["videoId": videoId]]
    }

    return [
        "contents": [
            "sectionListRenderer": [
                "contents": [
                    [
                        "itemSectionRenderer": [
                            "contents": [
                                ["tileRenderer": tileRenderer]
                            ]
                        ]
                    ]
                ]
            ]
        ]
    ]
}
