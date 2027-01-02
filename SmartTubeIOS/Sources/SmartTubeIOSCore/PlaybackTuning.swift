import Foundation

/// Playback timeouts and thresholds. The one place they are defined (CLAUDE.md).
public enum PlaybackTuning {
    /// Default total time `ResolutionPipeline` may spend across all `StreamSource`s before
    /// `loadAsync` falls through to the legacy IOS-client path. `ClientConfig.budgetSeconds`
    /// overrides it remotely.
    public static let streamResolutionBudget: Duration = .seconds(10)
    /// Longest the `webview-hls` source waits for `YouTubeWebViewHLSExtractor`.
    public static let webViewHLSSourceTimeout: Duration = .seconds(4)
    /// How long one racing stream may load in the player while another waits for its turn.
    public static let playerSlotLimit: Duration = .seconds(5)
    /// Longest the legacy IOS-client tail waits for the background BotGuard PO token.
    public static let poTokenLegacyWait: Duration = .seconds(2)
    /// A VISIONOS watch-page seed (visitorData + cookies) is reused this long while
    /// `visitorData` is unchanged. A network change clears `visitorData`, forcing a reseed.
    public static let visionOSSeedTTL: TimeInterval = 30 * 60
    /// `ClientConfigStore` refetches the remote client config at most this often.
    public static let clientConfigRefreshInterval: Duration = .seconds(6 * 3600)
    /// How long a prefetched VISIONOS HLS result stays usable. googlevideo URLs live ~6 h;
    /// stay well under that.
    public static let prefetchedStreamTTL: TimeInterval = 30 * 60
    /// At most this many prefetched streams are held at once ("the first few visible videos").
    public static let streamPrefetchLimit = 4
    /// A live stream within this many seconds of the seekable end counts as live (no
    /// forward seek, red Live badge). AVPlayer holds a few segments back from the end.
    public static let liveEdgeTolerance: TimeInterval = 10
    /// How long the player controls stay up after one of their menus opens.
    public static let menuControlsHold: TimeInterval = 30
}
