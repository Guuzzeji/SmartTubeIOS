import Foundation
import Testing

@testable import SmartTubeIOSCore

/// A switch the test flips by hand, so nothing waits on real time.
@MainActor
private final class Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

@MainActor
@Suite("PlayerSlot", .timeLimit(.minutes(1)))
struct PlayerSlotTests {
    private func waitForWaiters(_ count: Int, in slot: PlayerSlot) async {
        while slot.waiterCount != count { await Task.yield() }
    }

    private func neverExpires() -> PlayerSlot {
        let never = Gate()
        return PlayerSlot(sleep: { _ in await never.wait() })
    }

    @Test("Only one path holds the player at a time")
    func exclusive() async {
        let slot = neverExpires()
        let gate = Gate()
        var events: [String] = []
        let first = Task {
            await slot.run {
                events.append("A starts")
                await gate.wait()
                events.append("A ends")
                return false
            }
        }
        while events.isEmpty { await Task.yield() }
        let second = Task {
            await slot.run {
                events.append("B starts")
                return true
            }
        }
        await waitForWaiters(1, in: slot)
        gate.open()

        #expect(await first.value == false)
        #expect(await second.value)
        #expect(events == ["A starts", "A ends", "B starts"])
    }

    @Test("A waiting path never touches the player after another one won")
    func winnerClosesSlot() async {
        let slot = neverExpires()
        let gate = Gate()
        var started = false
        var loserRan = false
        let winner = Task {
            await slot.run {
                started = true
                await gate.wait()
                return true
            }
        }
        while !started { await Task.yield() }
        let loser = Task {
            await slot.run {
                loserRan = true
                return true
            }
        }
        await waitForWaiters(1, in: slot)
        gate.open()

        #expect(await winner.value)
        #expect(await loser.value == false)
        #expect(
            await slot.run {
                loserRan = true
                return true
            } == false)
        #expect(!loserRan)
    }

    @Test("A path that loads too long gives up only when another path waits")
    func overdueHolderGivesUp() async {
        let expiry = Gate()
        let expired = Gate()
        let slot = PlayerSlot(sleep: { _ in
            await expiry.wait()
            await expired.open()
        })
        let gaveUp = Gate()
        var didGiveUp = false
        var started = false
        let stuck = Task {
            await slot.run {
                slot.onGiveUp {
                    didGiveUp = true
                    gaveUp.open()
                }
                started = true
                await gaveUp.wait()
                return false
            }
        }
        while !started { await Task.yield() }
        expiry.open()
        await expired.wait()
        for _ in 0..<20 { await Task.yield() }
        #expect(!didGiveUp)

        #expect(await slot.run { true })
        #expect(didGiveUp)
        #expect(await stuck.value == false)
    }

    @Test("A cancelled waiter leaves the queue")
    func cancelledWaiter() async {
        let slot = neverExpires()
        let gate = Gate()
        var started = false
        var ran = false
        let holder = Task {
            await slot.run {
                started = true
                await gate.wait()
                return false
            }
        }
        while !started { await Task.yield() }
        let waiter = Task {
            await slot.run {
                ran = true
                return true
            }
        }
        await waitForWaiters(1, in: slot)
        waiter.cancel()
        #expect(await waiter.value == false)
        #expect(slot.waiterCount == 0)
        gate.open()
        _ = await holder.value
        #expect(!ran)
    }
}
