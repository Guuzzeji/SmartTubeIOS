import Foundation
import Testing

@testable import SmartTubeIOSCore

// MARK: - FixerFinalTests
//
// QA-073 (search Type filter: channels and playlists). Fixtures trimmed from live WEB
// /search responses (sp EgIQAg== and EgIQAw==, query "swift tutorial").

private func section(_ items: [[String: Any]]) -> [String: Any] {
    ["contents": ["sectionListRenderer": ["contents": [["itemSectionRenderer": ["contents": items]]]]]]
}

private func channelRenderer() -> [String: Any] {
    [
        "channelRenderer": [
            "channelId": "UCjdxyPMmtiBLrmsM2Ok-AUg",
            "title": ["simpleText": "swiftlessons"],
            "thumbnail": [
                "thumbnails": [
                    ["url": "//yt3.ggpht.com/abc=s88-c-k-c0x00ffffff-no-rj-mo", "width": 88, "height": 88],
                    ["url": "//yt3.ggpht.com/abc=s176-c-k-c0x00ffffff-no-rj-mo", "width": 176, "height": 176],
                ]
            ],
            "subscriberCountText": ["simpleText": "@swiftlessons"],
            "videoCountText": ["simpleText": "994K subscribers"],
        ] as [String: Any]
    ]
}

private func playlistLockup(id: String, type: String = "LOCKUP_CONTENT_TYPE_COURSE") -> [String: Any] {
    [
        "lockupViewModel": [
            "contentType": type,
            "contentId": id,
            "metadata": ["lockupMetadataViewModel": ["title": ["content": "Swift Basics (Beginner Level)"]]],
            "contentImage": [
                "collectionThumbnailViewModel": [
                    "primaryThumbnail": [
                        "thumbnailViewModel": [
                            "image": ["sources": [["url": "https://i.ytimg.com/vi/PwXgg9adkdM/hq720.jpg"]]],
                            "overlays": [
                                [
                                    "thumbnailOverlayBadgeViewModel": [
                                        "thumbnailBadges": [["thumbnailBadgeViewModel": ["text": "19 lessons"]]]
                                    ]
                                ]
                            ],
                        ]
                    ]
                ]
            ],
            // A playlist lockup's tap plays its first video; the old parse read it as that video.
            "rendererContext": [
                "commandContext": [
                    "onTap": ["innertubeCommand": ["watchEndpoint": ["videoId": "PwXgg9adkdM", "playlistId": id]]]
                ]
            ],
        ] as [String: Any]
    ]
}

@Suite("QA-073 search channels and playlists")
struct SearchCollectionParsingTests {
    let api = InnerTubeAPI()

    @Test("A channelRenderer is a channel placeholder: channelId == id, subscriber line, https avatar")
    func channel() async throws {
        let video = try #require(
            try await api.parseVideoGroup(from: section([channelRenderer()]), title: nil, collections: true).videos
                .first)
        #expect(video.id == "UCjdxyPMmtiBLrmsM2Ok-AUg")
        #expect(video.channelId == video.id)
        #expect(video.title == "swiftlessons")
        #expect(video.channelTitle == "994K subscribers")
        #expect(video.thumbnailURL?.absoluteString == "https://yt3.ggpht.com/abc=s176-c-k-c0x00ffffff-no-rj-mo")
    }

    @Test(
        "Playlist and course lockups are playlist placeholders, not their first video",
        arguments: [
            "LOCKUP_CONTENT_TYPE_COURSE", "LOCKUP_CONTENT_TYPE_PLAYLIST",
        ])
    func playlist(type: String) async throws {
        let json = section([playlistLockup(id: "PLwvDm4VfkdpiLvzZFJI6rVIBtdolrJBVB", type: type)])
        let video = try #require(try await api.parseVideoGroup(from: json, title: nil, collections: true).videos.first)
        #expect(video.id == "PLwvDm4VfkdpiLvzZFJI6rVIBtdolrJBVB")
        #expect(video.playlistId == video.id)
        #expect(video.title == "Swift Basics (Beginner Level)")
        #expect(video.channelTitle == "19 videos")
        #expect(video.thumbnailURL?.absoluteString == "https://i.ytimg.com/vi/PwXgg9adkdM/hq720.jpg")
    }

    @Test("A mix keeps playing its first video (it has no playlist page)")
    func mix() async throws {
        let json = section([playlistLockup(id: "RDPwXgg9adkdM", type: "LOCKUP_CONTENT_TYPE_PLAYLIST")])
        let video = try #require(try await api.parseVideoGroup(from: json, title: nil, collections: true).videos.first)
        #expect(video.id == "PwXgg9adkdM")
    }

    @Test("Feeds (no collections) are unchanged: channels skipped, playlist lockups play")
    func feedsUnchanged() async throws {
        let json = section([channelRenderer(), playlistLockup(id: "PLwvDm4VfkdpiLvzZFJI6rVIBtdolrJBVB")])
        let videos = try await api.parseVideoGroup(from: json, title: nil).videos
        #expect(videos.map(\.id) == ["PwXgg9adkdM"])
    }

    @Test("No Movie type: its results are paid or DRM rentals")
    func noMovie() {
        #expect(SearchFilter.VideoType.allCases.map(\.label) == ["Any type", "Video", "Channel", "Playlist"])
    }
}

// MARK: - QA-075 / QA-078 TV tiles
//
// Trimmed from live signed-in TVHTML5 responses: FEwhat_to_watch (tile cuixriFuDvY links its
// channel only in the name line) and VLPL8Wcg… (a deleted video: no title, only "No views").

private func tvTile(id: String, title: String?, lines: [[String: Any]]) -> [String: Any] {
    var meta: [String: Any] = ["lines": lines]
    if let title { meta["title"] = ["simpleText": title] }
    return [
        "tileRenderer": [
            "contentType": "TILE_CONTENT_TYPE_VIDEO",
            "contentId": id,
            "onSelectCommand": ["watchEndpoint": ["videoId": id]],
            "header": [
                "tileHeaderRenderer": [
                    "thumbnail": [
                        "thumbnails": [
                            ["url": "https://i.ytimg.com/vi/\(id)/hqdefault.jpg", "width": 480, "height": 360]
                        ]
                    ]
                ]
            ],
            "metadata": ["tileMetadataRenderer": meta],
        ] as [String: Any]
    ]
}

@Suite("QA-075 / QA-078 TV tiles")
struct FixerFinalTileTests {
    let api = InnerTubeAPI()

    @Test("A Home tile whose channel line links the channel gets that channelId")
    func channelFromLine() async throws {
        let channelLine: [String: Any] = [
            "lineRenderer": [
                "items": [
                    [
                        "lineItemRenderer": [
                            "text": [
                                "runs": [
                                    [
                                        "text": "Yves!",
                                        "navigationEndpoint": [
                                            "browseEndpoint": [
                                                "browseId": "UCC2vGNuGShEyCH3FcO-bvPg",
                                                "canonicalBaseUrl": "/channel/UCC2vGNuGShEyCH3FcO-bvPg",
                                            ]
                                        ],
                                    ] as [String: Any]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let json = section([tvTile(id: "cuixriFuDvY", title: "T", lines: [channelLine])])
        let video = try #require(try await api.parseVideoGroup(from: json, title: nil).videos.first)
        #expect(video.channelId == "UCC2vGNuGShEyCH3FcO-bvPg")
        #expect(video.channelTitle == "Yves!")
    }

    @Test("An unavailable playlist entry (no title) is dropped, its neighbours kept")
    func untitledDropped() async throws {
        let noViews: [String: Any] = [
            "lineRenderer": ["items": [["lineItemRenderer": ["text": ["simpleText": "No views"]]]]]
        ]
        let json = section([
            tvTile(id: "X1xGkOUug5Y", title: nil, lines: [noViews]),
            tvTile(id: "ldmIpC5tqqw", title: "Kept", lines: [noViews]),
        ])
        #expect(try await api.parseVideoGroup(from: json, title: nil).videos.map(\.id) == ["ldmIpC5tqqw"])
    }

    @Test("A tile without any channel link resolves its channel from /next's videoOwnerRenderer")
    func ownerChannelFromNext() async {
        let next: [String: Any] = [
            "contents": [
                "videoOwnerRenderer": [
                    "navigationEndpoint": ["browseEndpoint": ["browseId": "UCgPClNr5VSYC3syrDUIlzLw"]]
                ]
            ]
        ]
        #expect(await api.parseOwnerChannelId(from: next) == "UCgPClNr5VSYC3syrDUIlzLw")
    }

}
