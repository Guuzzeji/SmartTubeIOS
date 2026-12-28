import AVFoundation
import Foundation
import Observation
import Testing

@testable import SmartTubeIOS

/// The PiP window and headphones drive the AVPlayer directly, not the view model.
@Suite("Play and pause from outside the app", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct ExternalPlayPauseTests {
    @Test("An outside pause sticks, and an outside play is noticed")
    func outsidePauseThenPlay() async throws {
        let url = try makeSilence()
        defer { try? FileManager.default.removeItem(at: url) }
        let vm = PlaybackViewModel()
        vm.player.replaceCurrentItem(with: AVPlayerItem(url: url))
        vm.player.rate = 1
        vm.isPlaying = true

        vm.player.pause()
        await waitUntil(vm, isPlaying: false)
        #expect(vm.stallCount == 0, "a pause must not start stall recovery")

        vm.player.play()
        await waitUntil(vm, isPlaying: true)
        #expect(vm.player.rate == 1)
    }

    @Test(
        "Deliberate pauses never start stall recovery",
        arguments: [
            AVPlayer.RateDidChangeReason.setRateCalled, .appBackgrounded, .audioSessionInterrupted,
        ])
    func deliberatePause(reason: AVPlayer.RateDidChangeReason) {
        let vm = PlaybackViewModel()
        vm.isPlaying = true
        vm.handleRateChange(reason: reason)
        #expect(!vm.isPlaying)
        #expect(vm.stallCount == 0)
        // So playback still resumes after a call when this arrives before the interruption.
        #expect(vm.wasPlayingBeforeInterruption == (reason == .audioSessionInterrupted))
    }

    @Test("A failed rate change still starts stall recovery")
    func failureRecovers() {
        let vm = PlaybackViewModel()
        vm.isPlaying = true
        vm.handleRateChange(reason: .setRateFailed)
        #expect(!vm.isPlaying)
        #expect(vm.stallCount == 1)
    }

    private func waitUntil(_ vm: PlaybackViewModel, isPlaying expected: Bool) async {
        while vm.isPlaying != expected {
            await withCheckedContinuation { continuation in
                withObservationTracking {
                    _ = vm.isPlaying
                } onChange: {
                    continuation.resume()
                }
            }
        }
    }

    private func makeSilence() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).caf")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8000 * 30))
        buffer.frameLength = buffer.frameCapacity
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
        return url
    }
}
