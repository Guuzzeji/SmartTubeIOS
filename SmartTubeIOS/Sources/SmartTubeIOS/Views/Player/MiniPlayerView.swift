import AVFoundation
import SmartTubeIOSCore
import SwiftUI
import UIKit

// MARK: - MiniPlayerView

/// Floating in-app player shown while the AVPlayer video is minimized: the live video
/// (the shared PersistentPlayerHostView) in a 16:9 window above the tabs. Drag it to
/// any corner, fling it off the side to close, pinch to resize, tap to reopen the
/// watch page. Size and corner persist per device.
struct MiniPlayerView: View {
    enum Corner: String { case topLeading, topTrailing, bottomLeading, bottomTrailing }

    @Environment(PlayerStateStore.self) private var playerState
    @AppStorage("miniPlayer.width") private var width: Double = 220
    @AppStorage("miniPlayer.corner") private var corner: Corner = .bottomTrailing
    @GestureState(resetTransaction: Transaction(animation: AppMotion.snap)) private var drag: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1

    private static let widthRange: ClosedRange<Double> = 160...340
    private static let margin: CGFloat = 12
    /// Keeps the window above the floating tab bar.
    private static let tabBarClearance: CGFloat = 72

    var body: some View {
        GeometryReader { geo in
            let w = min(max(width * pinch, Self.widthRange.lowerBound), Self.widthRange.upperBound)
            let size = CGSize(width: w, height: w * 9 / 16)
            window(size: size)
                .position(center(of: corner, size: size, in: geo.size))
                .offset(drag)
                .gesture(dragGesture(size: size, container: geo.size))
                .simultaneousGesture(pinchGesture)
        }
        .transition(.scale(scale: 0.8).combined(with: .opacity))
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
            .overlay(alignment: .topTrailing) {
                glassButton(AppSymbol.xmark, label: "Close") { playerState.stop() }
                    .accessibilityIdentifier("miniPlayer.closeButton")
            }
            .overlay(alignment: .bottomLeading) {
                glassButton(vm.isPlaying ? AppSymbol.pause : AppSymbol.play, label: vm.isPlaying ? "Pause" : "Play") {
                    vm.togglePlayPause()
                }
                .accessibilityIdentifier("miniPlayer.playPauseButton")
            }
            .shadow(color: .black.opacity(0.3), radius: 16, y: 6)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .onTapGesture { playerState.expand() }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(playerState.playingVideo?.title ?? "Mini player")
            .accessibilityAction(named: "Open") { playerState.expand() }
            .accessibilityIdentifier("miniPlayer.bar")
    }

    private func glassButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .frame(width: 32, height: 32)
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .padding(6)
        .accessibilityLabel(label)
    }

    // MARK: - Placement

    private func center(of corner: Corner, size: CGSize, in container: CGSize) -> CGPoint {
        let leading = corner == .topLeading || corner == .bottomLeading
        let top = corner == .topLeading || corner == .topTrailing
        return CGPoint(
            x: leading ? Self.margin + size.width / 2 : container.width - Self.margin - size.width / 2,
            y: top ? Self.margin + size.height / 2 : container.height - Self.tabBarClearance - size.height / 2)
    }

    private func dragGesture(size: CGSize, container: CGSize) -> some Gesture {
        DragGesture()
            .updating($drag) { value, state, _ in state = value.translation }
            .onEnded { value in
                let start = center(of: corner, size: size, in: container)
                let end = CGPoint(
                    x: start.x + value.predictedEndTranslation.width,
                    y: start.y + value.predictedEndTranslation.height)
                // Flung past a side edge: close, like the YouTube app.
                if end.x < -size.width / 4 || end.x > container.width + size.width / 4 {
                    playerState.stop()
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
        container.backgroundColor = .black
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
