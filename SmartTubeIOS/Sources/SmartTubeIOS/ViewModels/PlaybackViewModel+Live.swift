import AVFoundation
import SmartTubeIOSCore

// MARK: - Live streams

extension PlaybackViewModel {

    /// On air now; replays of past streams play as normal videos.
    public var isLive: Bool { (playerInfo?.video ?? currentVideo)?.isLive ?? false }

    /// How far playback trails the live edge, in seconds.
    public var secondsBehindLive: TimeInterval {
        guard let liveWindow else { return 0 }
        return max(0, liveWindow.upperBound - (isScrubbing ? scrubTime : currentTime))
    }

    /// Playing at the live edge: there is nothing to skip forward to.
    public var isAtLiveEdge: Bool { secondsBehindLive < PlaybackTuning.liveEdgeTolerance }

    func refreshLiveWindow() {
        guard let range = player.currentItem?.seekableTimeRanges.last?.timeRangeValue else { return }
        let start = range.start.seconds
        let end = range.end.seconds
        guard start.isFinite, end.isFinite, end > start else { return }
        liveWindow = start...end
        guard liveWindowTask == nil else { return }
        liveWindowTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled, self.isLive else { return }
                self.refreshLiveWindow()
            }
        }
    }

    /// Jumps to the live edge and plays.
    public func goLive() {
        refreshLiveWindow()
        guard let liveWindow else { return }
        seek(to: liveWindow.upperBound)
        if !isPlaying {
            player.rate = Float(settings.playbackSpeed)
            isPlaying = true
            updateNowPlayingPlayback()
        }
        showControls()
    }
}
