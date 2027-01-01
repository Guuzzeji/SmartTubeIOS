import Testing

@testable import SmartTubeIOS

// MARK: - FullScreenStateTests
//
// The rules that drive the player's full screen state.

@Suite("Full screen state")
@MainActor
struct FullScreenStateTests {
    private final class Window {
        var rotations: [Bool] = []
    }

    private let window = Window()
    private let state: OrientationManager

    init() {
        let window = window
        state = OrientationManager { window.rotations.append($0) }
        state.playerAppeared(deviceIsLandscape: false)
    }

    @Test("Turning the phone sideways enters full screen; upright leaves it")
    func turning() {
        state.deviceTurned(isLandscape: true)
        #expect(state.isFullScreen)
        state.deviceTurned(isLandscape: false)
        #expect(!state.isFullScreen)
        #expect(window.rotations == [true, false])
    }

    @Test("The button leaves full screen after a turn, and the same position does not re-enter it")
    func buttonAfterTurn() {
        state.deviceTurned(isLandscape: true)
        state.toggleFullScreen()
        #expect(!state.isFullScreen)
        // Landscape left to landscape right, or flat and back.
        state.deviceTurned(isLandscape: true)
        #expect(!state.isFullScreen)
    }

    @Test("The button enters full screen with the phone upright, and picking it up again keeps it")
    func buttonWhileUpright() {
        state.toggleFullScreen()
        state.deviceTurned(isLandscape: false)
        #expect(state.isFullScreen)
    }

    @Test("Button, then sideways, then upright leaves full screen")
    func buttonThenTurnAndBack() {
        state.toggleFullScreen()
        state.deviceTurned(isLandscape: true)
        #expect(state.isFullScreen)
        state.deviceTurned(isLandscape: false)
        #expect(!state.isFullScreen)
        #expect(window.rotations == [true, false])
    }

    @Test("A video opened with the phone sideways starts full screen; closing it goes back to portrait")
    func openAndClose() {
        state.playerAppeared(deviceIsLandscape: true)
        #expect(state.isFullScreen)
        #expect(state.supportedOrientations == .landscape)
        state.playerDisappeared()
        #expect(!state.isFullScreen)
        #expect(state.supportedOrientations == .portrait)
    }
}
