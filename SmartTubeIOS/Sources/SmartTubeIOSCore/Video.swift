import Foundation

// MARK: - Video

/// Mirrors the Android `Video` data model.
public struct Video: Identifiable, Hashable, Codable, Sendable {
    /// "1 video" / "12 videos" (playlist rows and headers).
    public static func countText(_ count: Int) -> String {
        count == 1 ? "1 video" : "\(count) videos"
    }

    public let id: String  // videoId
    public var title: String
    public var channelTitle: String
    public var channelId: String?
    public var description: String?
    public var thumbnailURL: URL?
    public var duration: TimeInterval?  // seconds
    public var viewCount: Int?
    public var publishedAt: Date?
    /// Raw relative-date text from the API (e.g. "2 years ago", "3 months ago").
    /// Preserved for display so the UI shows the honest approximation instead of
    /// formatting the computed `publishedAt` as a precise "May 12"-style string.
    public var publishedTimeText: String?
    public var isLive: Bool
    public var isUpcoming: Bool
    public var isShort: Bool
    public var isMostRelevant: Bool = false
    public var watchProgress: Double?  // 0.0 – 1.0
    public var playlistId: String?
    public var playlistIndex: Int?
    /// The playlist-entry token for this video within the playlist it was fetched from
    /// (InnerTube's `playlistVideoRenderer.setVideoId`). Distinct from `id` (the video ID) —
    /// a playlist can hold the same video more than once, so removing an item from a playlist
    /// (`ACTION_REMOVE_VIDEO`) is keyed by this token, not by video ID. `nil` when the video
    /// wasn't fetched as part of a playlist listing.
    public var setVideoId: String?
    public var badges: [String]
    // Feed feedback tokens (session-scoped, from InnerTube menuRenderer)
    public var notInterestedToken: String?  // "Not interested" — hide this video
    public var dontLikeToken: String?  // "Don't like this video"
    public var hideChannelToken: String?  // "Don't recommend channel"
    // MARK: DeArrow overrides (applied from VideoPreloadCache after cache consume)
    public var deArrowTitle: String?
    public var deArrowThumbnailTimestamp: Double?
    /// Channel avatar from the feed item, when the renderer carries one (WEB feeds).
    public var channelAvatarURL: URL? = nil
    // MARK: Local playback (in-app downloads — never persisted to cache JSON)
    /// Transient local file URL set when playing a downloaded video.
    /// Excluded from `CodingKeys` — never persisted to JSON cache.
    public var localFileURL: URL? = nil
    /// `true` when this video refers to a local downloaded file rather than a remote stream.
    public var isDownloaded: Bool { localFileURL != nil }

    private enum CodingKeys: String, CodingKey {
        case id, title, channelTitle, channelId, description, thumbnailURL, duration
        case viewCount, publishedAt, publishedTimeText, isLive, isUpcoming, isShort
        case watchProgress, playlistId, playlistIndex, setVideoId, badges
        case notInterestedToken, dontLikeToken, hideChannelToken
        case deArrowTitle, deArrowThumbnailTimestamp, channelAvatarURL
        // localFileURL intentionally omitted — runtime only, never persisted to cache JSON
    }

    public init(
        id: String,
        title: String,
        channelTitle: String,
        channelId: String? = nil,
        description: String? = nil,
        thumbnailURL: URL? = nil,
        duration: TimeInterval? = nil,
        viewCount: Int? = nil,
        publishedAt: Date? = nil,
        publishedTimeText: String? = nil,
        isLive: Bool = false,
        isUpcoming: Bool = false,
        isShort: Bool = false,
        isMostRelevant: Bool = false,
        watchProgress: Double? = nil,
        playlistId: String? = nil,
        playlistIndex: Int? = nil,
        setVideoId: String? = nil,
        badges: [String] = [],
        notInterestedToken: String? = nil,
        dontLikeToken: String? = nil,
        hideChannelToken: String? = nil
    ) {
        self.id = id
        self.title = title
        self.channelTitle = channelTitle
        self.channelId = channelId
        self.description = description
        self.thumbnailURL = thumbnailURL
        self.duration = duration
        self.viewCount = viewCount
        self.publishedAt = publishedAt
        self.publishedTimeText = publishedTimeText
        self.isLive = isLive
        self.isUpcoming = isUpcoming
        self.isShort = isShort
        self.isMostRelevant = isMostRelevant
        self.watchProgress = watchProgress
        self.playlistId = playlistId
        self.playlistIndex = playlistIndex
        self.setVideoId = setVideoId
        self.badges = badges
        self.notInterestedToken = notInterestedToken
        self.dontLikeToken = dontLikeToken
        self.hideChannelToken = hideChannelToken
    }
}

// MARK: - Chapter

/// A named time-range bookmark within a video.
/// Mirrors Android's Chapter data class in YouTubeMediaItem.
public struct Chapter: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public let title: String
    public let startTime: TimeInterval  // seconds from the start

    public init(title: String, startTime: TimeInterval) {
        self.id = UUID()
        self.title = title
        self.startTime = startTime
    }
}

// MARK: - Convenience helpers

public extension Video {
    var formattedDuration: String {
        guard let duration else { return "" }
        return formatDuration(duration)
    }

    var formattedViewCount: String {
        guard let viewCount else { return "" }
        // YouTube style: "999", "1.2K", "12K", "123K", "1.8M", "1.8B"; truncated, never rounded up.
        let compact = viewCount.formatted(
            .number.notation(.compactName).rounded(rule: .down).locale(Locale(identifier: "en_US")))
        return "\(compact) views"
    }

    /// High-quality thumbnail URL using YouTube's image CDN (480×360, always available).
    var highQualityThumbnailURL: URL? {
        URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg")
    }

    /// #121: true when `watchProgress` (YouTube's own resume-progress signal, not a
    /// local-only tracker) is at or past `threshold`. `nil` watchProgress (never
    /// started, or the API didn't report one) is never considered watched.
    func isWatched(threshold: Double) -> Bool {
        guard let watchProgress else { return false }
        return watchProgress >= threshold
    }

    /// The URL the app's own Share actions hand to ShareLink (#104): a bare
    /// `youtu.be/<id>` short link with no `si=` or other tracking query parameters.
    var shareURL: URL? {
        URL(string: "https://youtu.be/\(id)")
    }

    /// Standard-definition thumbnail (640×480). Available for most videos.
    var sdThumbnailURL: URL? {
        URL(string: "https://i.ytimg.com/vi/\(id)/sddefault.jpg")
    }

    /// Medium-quality thumbnail (320×180, always available — last resort).
    var mqThumbnailURL: URL? {
        URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg")
    }

    /// Ordered static CDN fallbacks to try when `thumbnailURL` fails.
    /// Priority: sddefault (640×480) → hqdefault (480×360) → mqdefault (320×180).
    var thumbnailFallbackURLs: [URL] {
        [sdThumbnailURL, highQualityThumbnailURL, mqThumbnailURL].compactMap { $0 }
    }

    /// 1280×720; only exists when the video was uploaded in HD (404 otherwise).
    var maxResThumbnailURL: URL? {
        URL(string: "https://i.ytimg.com/vi/\(id)/maxresdefault.jpg")
    }

    /// Fallbacks after `maxResThumbnailURL`: hq720 (1280×720, 16:9) → standard chain.
    var highResThumbnailFallbackURLs: [URL] {
        [URL(string: "https://i.ytimg.com/vi/\(id)/hq720.jpg")].compactMap { $0 } + thumbnailFallbackURLs
    }
}

// MARK: - Row metadata

public extension Video {
    /// Short age for list rows: "Today", "3 days ago", the API's own "2 years ago",
    /// "Live", or "Scheduled for <date>". `nil` when nothing is known.
    func ageText(now: Date = Date(), calendar: Calendar = .current) -> String? {
        if isLive { return "Live" }
        if isUpcoming {
            guard let publishedAt else { return nil }
            return "Scheduled for \(publishedAt.formatted(date: .abbreviated, time: .shortened))"
        }
        guard let publishedAt else { return nil }
        let days = Int(now.timeIntervalSince(publishedAt) / 86_400)
        if days < 1 { return "Today" }
        // Recent videos: compute fresh so a cached "2 hours ago" never goes stale.
        if days < 7 { return days == 1 ? "1 day ago" : "\(days) days ago" }
        // Older: prefer YouTube's own text — publishedAt is approximate for those.
        if let raw = publishedTimeText {
            let cleaned = raw.replacingOccurrences(
                of: #"^(Streamed|Premiered|Started)\s+"#, with: "", options: .regularExpression
            ).trimmingCharacters(in: .whitespaces)
            if !cleaned.isEmpty { return cleaned }
        }
        let sameYear = calendar.component(.year, from: publishedAt) == calendar.component(.year, from: now)
        return sameYear
            ? publishedAt.formatted(.dateTime.month(.abbreviated).day())
            : publishedAt.formatted(.dateTime.month(.abbreviated).year())
    }

    /// "1.2M views · 3 days ago", skipping empty parts.
    func statsLine(now: Date = Date()) -> String {
        [formattedViewCount, ageText(now: now) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// The row's secondary line: "channel · 1.2M views · 3 days ago", skipping empty parts.
    /// Spaces inside a part and before each "·" are non-breaking, so a wrapped line breaks
    /// only between parts and never starts with a lone "·" (QA-035).
    func metadataLine(now: Date = Date()) -> String {
        [channelTitle, formattedViewCount, ageText(now: now) ?? ""]
            .filter { !$0.isEmpty }
            .map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }
            .joined(separator: "\u{00A0}· ")
    }
}
