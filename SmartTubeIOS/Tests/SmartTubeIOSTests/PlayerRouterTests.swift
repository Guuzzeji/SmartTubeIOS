import Foundation
import Testing

@testable import SmartTubeIOS
@testable import SmartTubeIOSCore

/// ADR-0010: AVPlayer is the default; TOS opens only for a video whose AVPlayer
/// streams were exhausted.
@MainActor
@Suite("PlayerRouter")
struct PlayerRouterTests {
    @Test("exhausted AVPlayer streams hand the video to the TOS embed")
    func exhaustedStreamsFallBackToTOS() {
        let api = InnerTubeAPI()
        let playerState = PlayerStateStore(api: api)
        let tosState = TOSPlayerStateStore()
        let router = PlayerRouter(playerState: playerState, tosState: tosState)
        let video = Video(id: "exhausted", title: "Test", channelTitle: "Channel")

        playerState.vm.onStreamsExhausted?(video)

        #expect(playerState.fallbackVideoId == video.id)
        #expect(playerState.presentation == .hidden)
        #expect(tosState.currentVideo?.id == video.id)
        #expect(tosState.presentation == .fullScreen)
        tosState.stop()
        _ = router
    }
}
