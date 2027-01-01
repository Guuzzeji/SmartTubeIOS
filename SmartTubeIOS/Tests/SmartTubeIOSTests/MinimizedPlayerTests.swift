import SmartTubeIOSCore
import Testing

@testable import SmartTubeIOS

// MARK: - MinimizedPlayerTests

@Suite("Minimized player")
@MainActor
struct MinimizedPlayerTests {
    private let store = PlayerStateStore(api: InnerTubeAPI())

    @Test("A video floats and may use Picture in Picture")
    func video() {
        #expect(!store.isVideoFloating && !store.isAudioDocked)
        store.minimize()
        #expect(store.isVideoFloating && !store.isAudioDocked)
        #expect(store.allowsPiP)
    }

    @Test("Audio only docks to the tab bar and never uses Picture in Picture")
    func audioOnly() {
        store.vm.isAudioOnlyMode = true
        #expect(!store.isAudioDocked)
        store.minimize()
        #expect(store.isAudioDocked && !store.isVideoFloating)
        #expect(!store.allowsPiP)
    }
}
