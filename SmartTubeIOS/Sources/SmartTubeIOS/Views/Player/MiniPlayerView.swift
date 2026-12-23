import AVFoundation
import SmartTubeIOSCore
import SwiftUI
import UIKit

// MARK: - MiniPlayerView

/// Floating in-app player shown while the AVPlayer video is minimized: the live video
/// (the shared PersistentPlayerHostView) in a 16:9 window above the tabs. Drag it to
/// any corner, fling it off the side to close, pinch to resize, tap to reopen the
/// watch page, which has the controls. Size and corner persist per device.
///
/// Always in the tab shell's overlay; the window itself comes and goes with
/// `presentation`, so its transition can start from the watch page's player rect.
struct MiniPlayerView: View {
    enum Corner: String { case topLeading, topTrailing, bottomLeading, bottomTrailing }

    @Environment(PlayerStateStore.self) private var playerState
    @AppStorage("miniPlayer.width") private var width: Double = 220
    @AppStorage("miniPlayer.corner") private var corner: Corner = .bottomTrailing
    @GestureState(resetTransaction: Transaction(animation: AppMotion.snap)) private var drag: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    /// Animated off a side edge on a fling; the window is removed once it is gone.
    @State private var exitOffset: CGSize = .zero

    private static let widthRange: ClosedRange<Double> = 160...340
    private static let margin: CGFloat = 12
    /// Keeps the window above the floating tab bar.
    private static let tabBarClearance: CGFloat = 72
    /// A release within this distance of the touch-down is a tap (UIKit's default slop).
    private static let tapSlop: CGFloat = 10

    var body: some View {
        GeometryReader { geo in
            let isMini = playerState.presentation == .miniPlayer
            let w = min(max(width * pinch, Self.widthRange.lowerBound), Self.widthRange.upperBound)
            let size = CGSize(width: w, height: w * 9 / 16)
            let center = center(of: corner, size: size, in: geo.size)
            if isMini {
                window(size: size)
                    .position(center)
                    .offset(drag)
                    .offset(exitOffset)
                    .onAppear { exitOffset = .zero }
                    .gesture(dragGesture(size: size, container: geo.size))
                    .simultaneousGesture(pinchGesture)
                    // In: shrink from the watch page's player into the corner. Out: fade
                    // (the video is already in the cover on expand, so only the shadow
                    // fades), sliding off the side after a fling.
                    .transition(
                        .asymmetric(
                            insertion: .modifier(
                                active: Morph(
                                    scale: geo.size.width / size.width,
                                    offset: CGSize(
                                        width: geo.size.width / 2 - center.x,
                                        height: geo.safeAreaInsets.top + geo.size.width * 9 / 32 - center.y)),
                                identity: Morph(scale: 1, offset: .zero)),
                            removal: .opacity))
            }
        }
        .animation(AppMotion.snap, value: playerState.presentation == .miniPlayer)
    }

    /// Scales about the window's own center, then moves it; the insertion's active
    /// state is the player rect at the top of the watch page.
    private struct Morph: ViewModifier {
        var scale: CGFloat
        var offset: CGSize

        func body(content: Content) -> some View {
            content.scaleEffect(scale).offset(offset)
        }
    }

    // MARK: - Window

    private func window(size: CGSize) -> some View {
        let vm = playerState.vm
        return MiniPlayerLayerView(hostView: playerState.playerHostView)
            .overlay(alignment: .bottom) {
                if vm.duration > 0 {
                    GeometryReader { bar in
                        Color.red.frame(width: bar.size.width * min(vm.currentTime / vm.duration, 1))
                    }
                    .frame(height: 2)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .shadow(color: .black.opacity(0.3), radius: 16, y: 6)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(playerState.playingVideo?.title ?? "Mini player")
            .accessibilityHint("Opens the video")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { playerState.expand() }
            .accessibilityAction(named: "Close") { playerState.stop() }
            .accessibilityIdentifier("miniPlayer.bar")
    }

    // MARK: - Placement

    private func center(of corner: Corner, size: CGSize, in container: CGSize) -> CGPoint {
        let leading = corner == .topLeading || corner == .bottomLeading
        let top = corner == .topLeading || corner == .topTrailing
        return CGPoint(
            x: leading ? Self.margin + size.width / 2 : container.width - Self.margin - size.width / 2,
            y: top ? Self.margin + size.height / 2 : container.height - Self.tabBarClearance - size.height / 2)
    }

    /// Tap-to-expand lives in here, not in onTapGesture: the window follows the
    /// finger, so a SwiftUI tap also fired at the end of every drag and reopened the
    /// watch page instead of leaving the window in its new corner.
    private func dragGesture(size: CGSize, container: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($drag) { value, state, _ in state = value.translation }
            .onEnded { value in
                if hypot(value.translation.width, value.translation.height) < Self.tapSlop {
                    playerState.expand()
                    return
                }
                let start = center(of: corner, size: size, in: container)
                let end = CGPoint(
                    x: start.x + value.predictedEndTranslation.width,
                    y: start.y + value.predictedEndTranslation.height)
                // Flung or dragged half-way past a side edge: slide off and close, like
                // the YouTube app. The drag offset springs back at the same time, so the
                // exit starts from the release point.
                if end.x < 0 || end.x > container.width {
                    let edge = end.x < 0 ? -container.width : container.width
                    withAnimation(AppMotion.snap) {
                        exitOffset = CGSize(
                            width: value.translation.width + edge, height: value.translation.height)
                    } completion: {
                        playerState.stop()
                    }
                    return
                }
                let left = end.x < container.width / 2
                let upper = end.y < container.height / 2
                withAnimation(AppMotion.snap) {
                    corner =
                        upper
                        ? (left ? .topLeading : .topTrailing)
                        : (left ? .bottomLeading : .bottomTrailing)
                }
            }
    }

    private var pinchGesture: some Gesture {
        MagnifyGesture()
            .updating($pinch) { value, state, _ in state = value.magnification }
            .onEnded { value in
                width = min(
                    max(width * value.magnification, Self.widthRange.lowerBound), Self.widthRange.upperBound)
            }
    }
}

// MARK: - MiniPlayerLayerView

/// UIViewRepresentable that embeds PersistentPlayerHostView as a subview.
/// UIView.addSubview transplants the hostView from the full-screen context
/// automatically — no explicit removeFromSuperview needed.
private struct MiniPlayerLayerView: UIViewRepresentable {
    let hostView: PersistentPlayerHostView

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        // Clear: the cover takes the host view a frame before SwiftUI removes this
        // window on expand, and a black container showed as a flash in the corner.
        container.backgroundColor = .clear
        hostView.videoGravity = .resizeAspectFill
        hostView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(hostView)
        NSLayoutConstraint.activate([
            hostView.topAnchor.constraint(equalTo: container.topAnchor),
            hostView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            hostView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            hostView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
