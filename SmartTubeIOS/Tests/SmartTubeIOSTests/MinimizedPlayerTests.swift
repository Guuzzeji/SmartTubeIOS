import CoreGraphics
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

    @Test("The watch page opens from where the window was put, and minimizes to the corner again")
    func placement() {
        store.minimize()
        store.miniPlayerOrigin = CGPoint(x: 40, y: 50)
        store.expand()
        #expect(store.miniPlayerOrigin != nil)
        store.didExpand()
        store.minimize()
        #expect(store.miniPlayerOrigin == nil)
    }

    @Test("The watch page is at rest only between opening and closing")
    func watchPageAtRest() {
        store.expand()
        #expect(!store.isWatchPageAtRest)
        store.didPresentWatchPage()
        #expect(store.isWatchPageAtRest)
        store.minimize()
        #expect(!store.isWatchPageAtRest)
        store.didPresentWatchPage()
        #expect(!store.isWatchPageAtRest, "closed before it had finished opening")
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

// MARK: - MiniPlayerLayoutTests

@Suite("Floating player release")
struct MiniPlayerLayoutTests {
    private let container = CGSize(width: 400, height: 780)

    private func release(
        _ corner: MiniPlayerLayout.Corner = .bottomTrailing, by translation: CGSize, at velocity: CGSize = .zero
    ) -> MiniPlayerLayout.Release {
        let frame = MiniPlayerLayout.frame(corner: corner, width: 220, in: container)
        return MiniPlayerLayout.release(
            at: frame.offsetBy(dx: translation.width, dy: translation.height), translation: translation,
            velocity: velocity, in: container, bottomInset: 34)
    }

    private func placed(by translation: CGSize, at velocity: CGSize = .zero) -> CGPoint? {
        guard case .place(let origin) = release(by: translation, at: velocity) else { return nil }
        return origin
    }

    @Test("Both corners rest at the bottom, inside the screen")
    func corners() {
        let left = MiniPlayerLayout.frame(corner: .bottomLeading, width: 220, in: container)
        let right = MiniPlayerLayout.frame(corner: .bottomTrailing, width: 220, in: container)
        #expect(left.minY == right.minY && left.midY > container.height / 2)
        #expect(left.minX == container.width - right.maxX && left.minX > 0)
        #expect(right.maxY < container.height)
    }

    @Test("A touch that barely moves is a tap")
    func tap() {
        #expect(release(by: CGSize(width: 4, height: 4)) == .tap)
    }

    @Test("Dropped anywhere on the screen, it stays there")
    func places() {
        let start = MiniPlayerLayout.frame(corner: .bottomTrailing, width: 220, in: container).origin
        #expect(placed(by: CGSize(width: -80, height: -300)) == CGPoint(x: start.x - 80, y: start.y - 300))
    }

    @Test("Dropped over an edge or the tab bar, it moves back just enough")
    func staysOnScreen() {
        let start = MiniPlayerLayout.frame(corner: .bottomTrailing, width: 220, in: container).origin
        #expect(placed(by: CGSize(width: 60, height: 60)) == start)
        #expect(placed(by: CGSize(width: 0, height: -900)) == CGPoint(x: start.x, y: 12))
    }

    @Test("A flick glides on but does not close, however fast")
    func flick() {
        let start = MiniPlayerLayout.frame(corner: .bottomTrailing, width: 220, in: container).origin
        #expect(
            placed(by: CGSize(width: -60, height: 0), at: CGSize(width: -500, height: 0))
                == CGPoint(x: start.x - 110, y: start.y))
        #expect(
            placed(by: CGSize(width: -60, height: 0), at: CGSize(width: -3000, height: 0))
                == CGPoint(x: 12, y: start.y))
    }

    @Test("Thrown at the edge it overlaps, it closes")
    func thrown() {
        #expect(
            release(by: CGSize(width: 40, height: 0), at: CGSize(width: 1500, height: 0))
                == .close(CGVector(dx: 1, dy: 0)))
        #expect(
            release(.bottomLeading, by: CGSize(width: -40, height: 0), at: CGSize(width: -1500, height: 0))
                == .close(CGVector(dx: -1, dy: 0)))
    }

    @Test("Dragged more than half off the screen, it closes at any speed")
    func offScreen() {
        #expect(release(by: CGSize(width: 130, height: 0)) == .close(CGVector(dx: 1, dy: 0)))
        #expect(release(.bottomLeading, by: CGSize(width: -130, height: 0)) == .close(CGVector(dx: -1, dy: 0)))
        #expect(release(by: CGSize(width: 0, height: 180)) == .close(CGVector(dx: 0, dy: 1)))
    }
}
