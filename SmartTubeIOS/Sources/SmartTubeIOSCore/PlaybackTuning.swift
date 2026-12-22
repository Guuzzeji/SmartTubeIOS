import Foundation

/// Playback timeouts and thresholds. The one place they are defined (AGENTS.md).
public enum PlaybackTuning {
    /// Total time `ResolutionPipeline` may spend across all `StreamSource`s before
    /// `loadAsync` falls through to the legacy IOS-client path.
    public static let streamResolutionBudget: Duration = .seconds(6)
}
