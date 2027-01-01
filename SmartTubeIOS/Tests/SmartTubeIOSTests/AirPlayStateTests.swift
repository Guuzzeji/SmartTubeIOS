import AVFoundation
import Testing

@testable import SmartTubeIOS

// MARK: - AirPlayStateTests
//
// When the player's AirPlay button turns blue.

@Suite("AirPlay state")
struct AirPlayStateTests {
    @Test("AirPods are not AirPlay")
    func airPlay() {
        #expect(!PlaybackViewModel.isAirPlay(externalPlayback: false, outputs: [.bluetoothA2DP]))
        #expect(!PlaybackViewModel.isAirPlay(externalPlayback: false, outputs: [.builtInSpeaker]))
        #expect(PlaybackViewModel.isAirPlay(externalPlayback: false, outputs: [.airPlay]))
        #expect(PlaybackViewModel.isAirPlay(externalPlayback: true, outputs: [.builtInSpeaker]))
    }
}
