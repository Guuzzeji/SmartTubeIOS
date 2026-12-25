import Foundation

/// Provides browse-related settings to core view models without depending on the app layer.
@MainActor
public protocol BrowseSettingsProviding: AnyObject {
    var hideMostRelevantSection: Bool { get }
    /// Drop videos already watched (locally or per YouTube) from Featured.
    var hideWatchedVideos: Bool { get }
    /// 0.0...1.0 — how far into a video counts as watched for `hideWatchedVideos`.
    var hideWatchedThreshold: Double { get }
}
