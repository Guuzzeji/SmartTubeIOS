import Foundation

// MARK: - PlayerSlot

/// Lets racing stream paths share one player without replacing each other's item.
///
/// Paths fetch in parallel, but only the slot's holder may touch the player. The first path
/// that plays closes the slot, so a loser can never replace the winner. A holder that is still
/// loading after `limit` is asked to give up when another path waits.
@MainActor
public final class PlayerSlot {
    private struct Waiter {
        let id: UUID
        let continuation: CheckedContinuation<Bool, Never>
    }

    private let limit: Duration
    private let sleep: @Sendable (Duration) async throws -> Void
    private var isHeld = false
    private var isClosed = false
    private var isOverdue = false
    private var waiters: [Waiter] = []
    private var limitTask: Task<Void, Never>?
    private var giveUp: (() -> Void)?

    /// - Parameter sleep: Waits out `limit`. Injectable so tests can expire it on demand.
    public init(
        limit: Duration = PlaybackTuning.playerSlotLimit,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.limit = limit
        self.sleep = sleep
    }

    var waiterCount: Int { waiters.count }

    /// Runs `body` while holding the slot. Returns false without running it when another path
    /// already won or the task is cancelled. `body` returns whether its stream plays.
    public func run(_ body: () async -> Bool) async -> Bool {
        guard await claim() else { return false }
        // Cancellation can land between being handed the slot and resuming here.
        let won = Task.isCancelled ? false : await body()
        release(won: won)
        return won
    }

    /// Sets what to do when the current holder has run out of time and another path waits.
    /// Call it from inside `run`. It is cleared when the holder releases the slot.
    public func onGiveUp(_ action: @escaping () -> Void) {
        giveUp = action
        askToGiveUpIfNeeded()
    }

    private func claim() async -> Bool {
        guard !isClosed, !Task.isCancelled else { return false }
        guard isHeld else {
            hold()
            return true
        }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else { return continuation.resume(returning: false) }
                waiters.append(Waiter(id: id, continuation: continuation))
                askToGiveUpIfNeeded()
            }
        } onCancel: {
            Task { @MainActor in self.removeWaiter(id) }
        }
    }

    private func hold() {
        isHeld = true
        isOverdue = false
        limitTask = Task { [weak self, limit, sleep] in
            try? await sleep(limit)
            guard !Task.isCancelled, let self else { return }
            isOverdue = true
            askToGiveUpIfNeeded()
        }
    }

    private func release(won: Bool) {
        limitTask?.cancel()
        giveUp = nil
        isHeld = false
        if won {
            isClosed = true
            waiters.forEach { $0.continuation.resume(returning: false) }
            waiters = []
        } else if !waiters.isEmpty {
            hold()
            waiters.removeFirst().continuation.resume(returning: true)
        }
    }

    private func askToGiveUpIfNeeded() {
        guard isOverdue, !waiters.isEmpty, let giveUp else { return }
        self.giveUp = nil
        giveUp()
    }

    private func removeWaiter(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(returning: false)
    }
}

/// The slot of the race the current task belongs to; nil outside a race.
public enum PlayerRace {
    @TaskLocal public static var slot: PlayerSlot?
}
