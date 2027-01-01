import SmartTubeIOSCore
import Testing

@testable import SmartTubeIOS

// MARK: - AudioOnlyFallbackTests
//
// The "Audio only" row shows `isAudioOnlyMode`. A video whose audio-only stream fails turns
// it off for that video only.

@Suite("Audio only after a fallback to video")
@MainActor
struct AudioOnlyFallbackTests {
    private let vm = PlaybackViewModel()
    private var settings = AppSettings()

    init() {
        settings.audioOnlyMode = true
        vm.updateSettings(settings)
        vm.isAudioOnlyMode = false  // the audio-only stream failed
    }

    @Test("Another setting does not turn it back on")
    func unrelatedSetting() {
        var changed = settings
        changed.playbackSpeed = 1.5
        vm.updateSettings(changed)
        #expect(!vm.isAudioOnlyMode)
    }

    @Test("The next video starts from the setting")
    func nextVideo() {
        vm.resetAudio()
        #expect(vm.isAudioOnlyMode)
    }

    @Test("Changing the setting itself applies")
    func settingChanged() {
        var changed = settings
        changed.audioOnlyMode = false
        vm.updateSettings(changed)
        changed.audioOnlyMode = true
        vm.updateSettings(changed)
        #expect(vm.isAudioOnlyMode)
    }
}
