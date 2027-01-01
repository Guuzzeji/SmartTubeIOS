import Foundation
import SmartTubeIOSCore
import os

private let playerLog = AppLogger(category: "Player")

// MARK: - Controls Overlay Visibility

extension PlaybackViewModel {

    public func showControls() {
        playerLog.debug("[controls] showControls — isScrubbing=\(self.isScrubbing)")
        controlsVisible = true
        scheduleControlsHide()
    }

    /// Cancels the auto-hide timer without hiding controls.
    /// Call this when an overlay (more menu, picker) opens so the transport
    /// controls remain visible behind the overlay for as long as it is open.
    public func cancelControlsHide() {
        playerLog.debug("[controls] cancelControlsHide — pausing auto-hide timer")
        controlsTimer?.cancel()
        controlsTimer = nil
    }

    public func toggleControls() {
        playerLog.notice("[controls] toggleControls — controlsVisible=\(self.controlsVisible)")
        if controlsVisible {
            controlsTimer?.cancel()
            controlsVisible = false
        } else {
            showControls()
        }
    }

    /// Call when one of the player's menus opens: hiding the controls removes the menu's
    /// button, which closes the menu.
    func holdControlsForMenu() {
        // ponytail: SwiftUI has no "menu closed" event, so closing a menu without a choice
        // leaves the controls up for the rest of this time (or until a tap).
        scheduleControlsHide(after: PlaybackTuning.menuControlsHold)
    }

    func scheduleControlsHide(after hold: Double? = nil) {
        // UI-testing: when --uitesting-show-controls is active, controls must never
        // auto-hide so XCUITest can always click player.nextBtn. Any call that restarts
        // the timer (e.g. from readyToPlay → showControls()) is suppressed here.
        // Fix #125: in landscape (fullscreen), give the user 50% more time before controls
        // disappear. The default timeout (from AppSettings) is 4 s → 6 s in landscape.
        let timeout =
            hold
            ?? (OrientationManager.shared.isFullScreen
                ? Double(settings.controlsHideTimeout) * 1.5
                : Double(settings.controlsHideTimeout))
        playerLog.debug(
            "[controls] scheduleControlsHide — resetting \(timeout)s timer (fullScreen=\(OrientationManager.shared.isFullScreen)), isScrubbing=\(self.isScrubbing)"
        )
        controlsTimer?.cancel()
        controlsTimer = Task {
            try? await Task.sleep(for: .seconds(timeout))
            playerLog.debug("[controls] timer fired — isCancelled=\(Task.isCancelled) isScrubbing=\(self.isScrubbing)")
            guard !Task.isCancelled else {
                playerLog.debug("[controls] hide suppressed (cancelled)")
                return
            }
            if !self.isScrubbing {
                playerLog.debug("[controls] hiding controls")
                self.controlsVisible = false
            } else {
                // Still scrubbing — commitScrub will call showControls when the user
                // lifts their finger, but reschedule as a safety net for edge cases.
                playerLog.debug("[controls] hide suppressed (still scrubbing) — rescheduling")
                self.scheduleControlsHide()
            }
        }
    }
}
