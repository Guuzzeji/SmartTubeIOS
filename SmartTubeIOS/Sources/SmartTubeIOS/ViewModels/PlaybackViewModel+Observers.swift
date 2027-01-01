import AVFoundation
import MediaPlayer
import SmartTubeIOSCore
import os

private let playerLog = AppLogger(category: "Player")

// MARK: - AVPlayer Observers

extension PlaybackViewModel {

    func setupTimeObserver() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: nil) { [weak self] time in
            guard let self else { return }
            let seconds = time.seconds
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Don't overwrite the slider position or trigger SponsorBlock auto-seeks
                // while the user is scrubbing. Auto-seeks call seek() → showControls() →
                // scheduleControlsHide(), which cancels and restarts the 4 s hide-timer
                // every 0.5 s, preventing controls from ever auto-hiding post-scrub.
                guard !self.isScrubbing else { return }
                guard !self.sponsorBlockManager.isSkippingSegment else { return }
                // Suspend time updates during a quality-change transition: the new
                // AVPlayerItem is not yet ready and player.currentTime() may return 0
                // or a stale value. currentTime is restored by qualityItemDidBecomeReady.
                guard !self.isQualityChangePending else { return }
                self.currentTime = seconds
                if self.isLive { self.refreshLiveWindow() }
                self.checkSponsorSkip(at: seconds)
                self.updateCaptionCue(for: seconds)
                if self.isPlaying, self.settings.historyState == .enabled, self.duration > 0 {
                    await self.tracker.checkpointIfDue(position: seconds, duration: self.duration)
                }
            }
        }
    }

    /// One end observer for whichever item is current. Items are installed from many
    /// load, fallback, audio-only and quality paths; per-item observers missed most of
    /// them (the default VisionOS HLS path had none), so autoplay never fired.
    func setupEndObserver() {
        endObserverTask = Task { [weak self] in
            let notifications = NotificationCenter.default.notifications(
                named: AVPlayerItem.didPlayToEndTimeNotification)
            for await note in notifications {
                guard let self else { return }
                guard (note.object as AnyObject?) === self.player.currentItem else { continue }
                playerLog.notice("[end] didPlayToEnd id=\(self.currentVideo?.id ?? "nil")")
                self.handlePlaybackEnd()
            }
        }
    }

    /// Keeps `isPlaying` in sync when something other than this view model drives the
    /// player: the PiP window, unplugged headphones, an audio session interruption.
    func setupRateObserver() {
        removeRateObserver()
        rateObserver = NotificationCenter.default.addObserver(
            forName: AVPlayer.rateDidChangeNotification, object: player, queue: nil
        ) { [weak self] note in
            let reason = note.userInfo?[AVPlayer.rateDidChangeReasonKey] as? AVPlayer.RateDidChangeReason
            Task { @MainActor [weak self] in self?.handleRateChange(reason: reason) }
        }
    }

    func removeRateObserver() {
        if let rateObserver { NotificationCenter.default.removeObserver(rateObserver) }
        rateObserver = nil
    }

    /// Our own play/pause calls set `isPlaying` in the same turn, so by the time this runs
    /// a mismatch with `player.rate` means the change came from outside.
    func handleRateChange(reason: AVPlayer.RateDidChangeReason?) {
        guard player.rate == 0 else {
            wasPlayingBeforeInterruption = false
            if !isPlaying {
                playerLog.notice("[rateObserver] started from outside — syncing isPlaying=true")
                isPlaying = true
            }
            updateNowPlayingPlayback()
            return
        }
        // rate→0 within 1 s of the end is the video finishing: didPlayToEndTime follows and
        // handlePlaybackEnd() takes over. Recovery would seek back and fight the ending.
        let nearEnd = duration > 0 && currentTime >= duration - 1.0
        guard isPlaying, !isSwappingItem, !isHandlingAudioInterruption, !nearEnd else { return }
        isPlaying = false
        updateNowPlayingPlayback()
        playerLog.notice("[rateObserver] rate→0 while isPlaying=true — reason=\(reason?.rawValue ?? "nil")")
        switch reason {
        case .setRateCalled, .appBackgrounded:
            // A deliberate pause, not a stall: recovering would undo the user's pause.
            return
        case .audioSessionInterrupted:
            // May arrive before interruptionNotification, which reads isPlaying.
            wasPlayingBeforeInterruption = true
            return
        default:
            recoverFromStall()
        }
    }

    private func recoverFromStall() {
        self.stallCount += 1
        if self.firstRapidStallTime == nil { self.firstRapidStallTime = Date() }
        // Stall recovery: mirror the AVPlayerItemPlaybackStalled path (#193).
        // Wait 2 s for the system to self-heal (audio route change, interruption
        // resume, etc.), then nudge the pipeline if still stalled. Guard on
        // !isPlaying (already set above) rather than isPlaying, and also on
        // !isSwappingItem to avoid interfering with intentional item swaps.
        // Capped at 3 attempts per item, same as the notification-based path.
        let recoveryCount = self.stallCount
        let elapsed = self.firstRapidStallTime.map { Date().timeIntervalSince($0) } ?? 0
        let isRapidRepeat = elapsed < 30
        if recoveryCount >= 3 && isRapidRepeat && self.exhaustiveRetryTask == nil {
            // Rapid stall loop: seeks are re-stalling immediately because the
            // format URL is expired or rate-limited (CDN returns the same broken
            // URL after each seek). Escalate to exhaustiveRetry instead of
            // another wasted seek. Guard on exhaustiveRetryTask == nil to avoid
            // launching duplicate retries if further stalls fire during retry.
            if let video = self.currentVideo {
                playerLog.notice(
                    "[rateObserver] rapid stall loop — \(recoveryCount) stalls in \(Int(elapsed))s — escalating to exhaustiveRetry"
                )
                let loopError = NSError(
                    domain: "SmartTube.PlaybackStall",
                    code: 2,
                    userInfo: [
                        NSLocalizedDescriptionKey:
                            "Stall loop \(recoveryCount)× in \(Int(elapsed))s — format unrecoverable, escalating"
                    ]
                )
                self.exhaustiveRetryTask = Task {
                    await self.exhaustiveRetry(video: video, originalError: loopError)
                }
            }
        } else if recoveryCount <= 3 {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let self, !self.isPlaying, self.player.rate == 0,
                    !self.isQualityChangePending, !self.isSwappingItem
                else { return }
                let seekT = self.currentTime
                playerLog.notice(
                    "[rateObserver] recovery#\(recoveryCount): seeking to \(seekT)s to flush pipeline")
                self.player.seek(
                    to: CMTime(seconds: seekT, preferredTimescale: 600),
                    toleranceBefore: .zero,
                    toleranceAfter: CMTime(seconds: 1, preferredTimescale: 600)
                ) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self, !self.isPlaying, self.player.rate == 0 else { return }
                        self.player.rate = Float(self.settings.playbackSpeed)
                        self.isPlaying = true
                        playerLog.notice(
                            "[rateObserver] recovery#\(recoveryCount): rate restored, isPlaying=true")
                    }
                }
            }
        }
    }

    func setupAirPlayObserver() {
        airPlayObserver = player.observe(\.isExternalPlaybackActive, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.updateAirPlayState() }
        }
        // Sound-only AirPlay (HomePod) is not external playback; it shows in the audio route.
        audioRouteTask = Task { [weak self] in
            let changes = NotificationCenter.default.notifications(named: AVAudioSession.routeChangeNotification)
            for await _ in changes.map({ _ in () }) { self?.updateAirPlayState() }
        }
        updateAirPlayState()
    }

    private func updateAirPlayState() {
        isAirPlaying = Self.isAirPlay(
            externalPlayback: player.isExternalPlaybackActive,
            outputs: AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType))
    }

    /// AirPods and other Bluetooth outputs are not AirPlay.
    nonisolated static func isAirPlay(externalPlayback: Bool, outputs: [AVAudioSession.Port]) -> Bool {
        externalPlayback || outputs.contains(.airPlay)
    }
}
