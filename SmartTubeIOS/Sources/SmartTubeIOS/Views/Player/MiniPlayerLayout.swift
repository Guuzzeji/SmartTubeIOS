import CoreGraphics

// MARK: - MiniPlayerLayout

/// Where the floating player appears, where it may rest and what letting go of it does. Shared
/// by the window itself (MiniPlayerView) and the watch page, which shrinks into the same frame.
enum MiniPlayerLayout {
    /// Minimizing always lands here, within reach of the thumb; from there it can go anywhere.
    enum Corner: String { case bottomLeading, bottomTrailing }

    enum Release: Equatable {
        case tap
        /// Stays here (the window's origin).
        case place(CGPoint)
        /// Leaves the screen; the vector points the way out.
        case close(CGVector)
    }

    static let defaultWidth: Double = 220
    static let widthRange: ClosedRange<Double> = 160...340
    static let cornerRadius: CGFloat = 12
    private static let margin: CGFloat = 12
    /// Keeps the window above the floating tab bar.
    private static let tabBarClearance: CGFloat = 72
    /// A release within this distance of the touch-down is a tap (UIKit's default slop).
    private static let tapSlop: CGFloat = 10
    /// Points per second; an ordinary drag across the screen stays well below it.
    private static let throwSpeed: CGFloat = 1200

    /// The frame it appears in, inside the safe area.
    static func frame(corner: Corner, width: CGFloat, in container: CGSize) -> CGRect {
        let height = width * 9 / 16
        return CGRect(
            x: corner == .bottomLeading ? margin : container.width - margin - width,
            y: container.height - tabBarClearance - height,
            width: width, height: height)
    }

    /// The nearest origin that keeps the whole window on the screen and above the tab bar.
    static func resting(_ frame: CGRect, in container: CGSize) -> CGPoint {
        CGPoint(
            x: max(margin, min(frame.minX, container.width - margin - frame.width)),
            y: max(margin, min(frame.minY, container.height - tabBarClearance - frame.height)))
    }

    /// Closing takes intent: the window is more than half off the screen, or it is thrown
    /// at a side edge it already overlaps. Anything else leaves it where it was let go.
    /// - Parameters:
    ///   - now: Where the window is at the release.
    ///   - bottomInset: The safe area below `container`; the screen ends there.
    static func release(
        at now: CGRect, translation: CGSize, velocity: CGSize, in container: CGSize, bottomInset: CGFloat
    ) -> Release {
        guard hypot(translation.width, translation.height) >= tapSlop else { return .tap }
        if now.midX < 0 { return .close(CGVector(dx: -1, dy: 0)) }
        if now.midX > container.width { return .close(CGVector(dx: 1, dy: 0)) }
        if now.midY > container.height + bottomInset { return .close(CGVector(dx: 0, dy: 1)) }
        if abs(velocity.width) > throwSpeed, abs(velocity.width) > 2 * abs(velocity.height) {
            if velocity.width < 0, now.minX < 0 { return .close(CGVector(dx: -1, dy: 0)) }
            if velocity.width > 0, now.maxX > container.width { return .close(CGVector(dx: 1, dy: 0)) }
        }
        // A tenth of a second ahead: a flick glides on, a careful drop stays put.
        return .place(resting(now.offsetBy(dx: velocity.width * 0.1, dy: velocity.height * 0.1), in: container))
    }
}
