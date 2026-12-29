import Foundation
import os

private let tubeLog = Logger(subsystem: appSubsystem, category: "InnerTube")

// MARK: - Videos the user cannot watch: members-only uploads, YouTube movies and TV shows
//
// All four video parsers in InnerTubeAPI+VideoRenderers.swift ask here, so every feed, search
// and playlist agrees. Only badges and types decide, never titles. Styles and labels come from
// live WEB and TV responses (2026-12-28); labels are English because every request sends `hl: en`.

extension InnerTubeAPI {

    /// WEB `videoRenderer`, `compactVideoRenderer`, `playlistVideoRenderer` and similar.
    func isUnwatchable(renderer: [String: Any], videoId: String) -> Bool {
        let overlays = renderer["thumbnailOverlays"] as? [[String: Any]] ?? []
        return logged(
            Self.unwatchableReason(overlays: overlays, badges: renderer["badges"] as? [[String: Any]] ?? []), videoId)
    }

    /// WEB `lockupViewModel`: movies are typed MOVIE; badges sit in the metadata rows.
    func isUnwatchable(lockup: [String: Any], videoId: String) -> Bool {
        if lockup["contentType"] as? String == "LOCKUP_CONTENT_TYPE_MOVIE" { return logged("movie", videoId) }
        let metadata = (lockup["metadata"] as? [String: Any])?["lockupMetadataViewModel"] as? [String: Any]
        let content = (metadata?["metadata"] as? [String: Any])?["contentMetadataViewModel"] as? [String: Any]
        let badges = (content?["metadataRows"] as? [[String: Any]] ?? []).flatMap {
            $0["badges"] as? [[String: Any]] ?? []
        }
        return logged(Self.unwatchableReason(overlays: [], badges: badges), videoId)
    }

    /// TV `tileRenderer`: badges are items of the metadata lines, next to the views and the
    /// date. Some tiles use plain "Members only" text instead.
    func isUnwatchable(tileMetadata: [String: Any]?, overlays: [[String: Any]]?, videoId: String) -> Bool {
        let items = (tileMetadata?["lines"] as? [[String: Any]] ?? []).dropFirst()
            .flatMap { ($0["lineRenderer"] as? [String: Any])?["items"] as? [[String: Any]] ?? [] }
            .compactMap { $0["lineItemRenderer"] as? [String: Any] }
        let hasMembersOnlyText = items.contains {
            ($0["text"] as? [String: Any]).flatMap { extractText($0) }?.lowercased().contains("members only") == true
        }
        if hasMembersOnlyText { return logged("members-only", videoId) }
        let badges =
            (tileMetadata?["badges"] as? [[String: Any]] ?? []) + items.compactMap { $0["badge"] as? [String: Any] }
        return logged(Self.unwatchableReason(overlays: overlays ?? [], badges: badges), videoId)
    }

    private func logged(_ reason: String?, _ videoId: String) -> Bool {
        guard let reason else { return false }
        tubeLog.notice("dropping unwatchable video (\(reason, privacy: .public)) id=\(videoId, privacy: .public)")
        return true
    }

    /// Why a video is hidden, or nil for a normal one. `badges` holds `metadataBadgeRenderer`
    /// (TV and older WEB shapes) or `badgeViewModel` (lockups) objects.
    private static func unwatchableReason(overlays: [[String: Any]], badges: [[String: Any]]) -> String? {
        if overlays.contains(where: { $0["thumbnailOverlayMembershipBadgeRenderer"] != nil }) {
            return "members-only"
        }
        return badges.lazy.compactMap(unwatchableReason(badge:)).first
    }

    private static func unwatchableReason(badge: [String: Any]) -> String? {
        let old = badge["metadataBadgeRenderer"] as? [String: Any]
        let new = badge["badgeViewModel"] as? [String: Any]
        let style = (old?["style"] ?? new?["badgeStyle"]) as? String ?? ""
        let label = ((old?["label"] ?? new?["badgeText"]) as? String ?? "").lowercased()
        let iconType = (old?["icon"] as? [String: Any])?["iconType"] as? String ?? ""
        if style.hasSuffix("MEMBERS_ONLY") || iconType.hasPrefix("MEMBERS") || label.contains("member") {
            return "members-only"
        }
        switch style {
        case "BADGE_STYLE_TYPE_YPC", "BADGE_COMMERCE":
            // Ordinary videos carry this style too, with the label "Fundraiser".
            let paidLabels = ["free with ads", "buy", "rent", "buy or rent", "try now"]
            return paidLabels.contains(label) ? "movie or show" : nil
        case "BADGE_STYLE_TYPE_MEDIA", "BADGE_MEDIA":
            return "movie or show"  // age rating, e.g. "PG-13" or "TV-14"
        case "BADGE_STYLE_TYPE_SIMPLE_BLUE_ICON", "BADGE_SIMPLE_BLUE_ICON":
            return "paid channel"  // e.g. "HBO Max"
        default:
            return nil
        }
    }
}
