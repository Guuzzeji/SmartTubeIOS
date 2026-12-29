import Foundation
import Testing

@testable import SmartTubeIOSCore

// Members-only videos, YouTube movies and TV shows never reach a list, whichever renderer
// carries them. Badge shapes are trimmed from live WEB and TV responses (2026-12-28).

@Suite("Unwatchable videos are hidden")
struct UnwatchableVideoFilterTests {

    private let api = InnerTubeAPI()

    /// One badge in both spellings: `metadataBadgeRenderer` (TV, older WEB) and `badgeViewModel` (lockups).
    struct Badge: Sendable, CustomTestStringConvertible {
        let oldStyle: String
        let newStyle: String
        let label: String
        var testDescription: String { label }
        var old: [String: Any] { ["metadataBadgeRenderer": ["style": oldStyle, "label": label]] }
        var new: [String: Any] { ["badgeViewModel": ["badgeStyle": newStyle, "badgeText": label]] }
    }

    static let blocked =
        ["Free with ads", "Buy", "Rent", "Buy or rent", "Try now"].map {
            Badge(oldStyle: "BADGE_STYLE_TYPE_YPC", newStyle: "BADGE_COMMERCE", label: $0)
        } + [
            // A label in another language: the style alone must be enough.
            Badge(
                oldStyle: "BADGE_STYLE_TYPE_MEMBERS_ONLY", newStyle: "BADGE_MEMBERS_ONLY", label: "Nur für Abonnenten"),
            Badge(oldStyle: "BADGE_STYLE_TYPE_MEDIA", newStyle: "BADGE_MEDIA", label: "PG-13"),
            Badge(oldStyle: "BADGE_STYLE_TYPE_SIMPLE_BLUE_ICON", newStyle: "BADGE_SIMPLE_BLUE_ICON", label: "HBO Max"),
        ]

    static let allowed = [
        // Fundraisers share the paid style (seen live on FRONTLINE documentaries).
        Badge(oldStyle: "BADGE_STYLE_TYPE_YPC", newStyle: "BADGE_COMMERCE", label: "Fundraiser"),
        Badge(oldStyle: "BADGE_STYLE_TYPE_SIMPLE", newStyle: "BADGE_DEFAULT", label: "4K"),
        Badge(oldStyle: "BADGE_STYLE_TYPE_SIMPLE", newStyle: "BADGE_DEFAULT", label: "6 products"),
    ]

    private func tile(_ badge: Badge, title: String) -> [String: Any] {
        let lines: [[String: Any]] = [
            ["lineRenderer": ["items": [["lineItemRenderer": ["text": ["simpleText": "Channel"]]]]]],
            ["lineRenderer": ["items": [["lineItemRenderer": ["badge": badge.old]]]]],
        ]
        return [
            "tileRenderer": [
                "contentType": "TILE_CONTENT_TYPE_VIDEO",
                "onSelectCommand": ["watchEndpoint": ["videoId": "vid"]],
                "metadata": ["tileMetadataRenderer": ["title": ["simpleText": title], "lines": lines]],
            ]
        ]
    }

    private func lockup(
        _ badge: Badge, title: String, contentType: String = "LOCKUP_CONTENT_TYPE_VIDEO"
    ) -> [String: Any] {
        let rows: [[String: Any]] = [
            ["metadataParts": [["text": ["content": "Channel"]]]],
            ["badges": [badge.new]],
        ]
        let metadata: [String: Any] = [
            "title": ["content": title], "metadata": ["contentMetadataViewModel": ["metadataRows": rows]],
        ]
        let onTap: [String: Any] = ["innertubeCommand": ["watchEndpoint": ["videoId": "vid"]]]
        return [
            "lockupViewModel": [
                "contentType": contentType,
                "rendererContext": ["commandContext": ["onTap": onTap]],
                "metadata": ["lockupMetadataViewModel": metadata],
            ]
        ]
    }

    /// The same video in every shape the feeds use.
    private func shapes(_ badge: Badge, title: String = "Test video") -> [String: [String: Any]] {
        let web: [String: Any] = ["videoId": "vid", "title": ["simpleText": title], "badges": [badge.old]]
        return [
            "tile": tile(badge, title: title),
            "lockup": lockup(badge, title: title),
            "video": ["videoRenderer": web],
            "playlist": ["playlistVideoRenderer": web],
        ]
    }

    private func parsedIds(_ item: [String: Any]) async throws -> [String] {
        try await api.parseVideoGroupForTesting(["items": [item]], title: nil).videos.map(\.id)
    }

    @Test("Blocked badge drops the video in every shape", arguments: blocked)
    func blockedBadgeDrops(badge: Badge) async throws {
        for (shape, item) in shapes(badge) {
            #expect(try await parsedIds(item).isEmpty, "\(shape) with \(badge.label)")
        }
    }

    @Test("Ordinary badge keeps the video in every shape", arguments: allowed)
    func ordinaryBadgeKeeps(badge: Badge) async throws {
        for (shape, item) in shapes(badge) {
            #expect(try await parsedIds(item) == ["vid"], "\(shape) with \(badge.label)")
        }
    }

    @Test(
        "Titles never decide",
        arguments: ["Members only explained", "Movie review", "Free with ads: is it worth it?", "Official Trailer"])
    func titlesAreIgnored(title: String) async throws {
        for (shape, item) in shapes(Self.allowed[1], title: title) {
            #expect(try await parsedIds(item) == ["vid"], "\(shape)")
        }
    }

    @Test("A lockup typed MOVIE is dropped without any paid badge")
    func movieLockupDrops() async throws {
        let movie = lockup(Self.allowed[1], title: "Film", contentType: "LOCKUP_CONTENT_TYPE_MOVIE")
        #expect(try await parsedIds(movie).isEmpty)
    }
}
