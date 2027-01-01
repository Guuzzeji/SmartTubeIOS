import AVFoundation
import SmartTubeIOSCore
import SwiftUI
import UIKit

// MARK: - MiniPlayerView

/// Floating in-app player shown while the AVPlayer video is minimized: the live video
/// (the shared PersistentPlayerHostView) in a 16:9 window above the tabs. It follows the
/// finger and stays where it is dropped; drag it off the screen or throw it at the side
/// to close, pinch to resize, tap to reopen the watch page, which has the controls. Size
/// and side persist per device.
///
/// It appears in place, in a bottom corner: the watch page has already shrunk into this
/// frame (WatchView).
struct MiniPlayerView: View {
    @Environment(PlayerStateStore.self) private var playerState
    @AppStorage("miniPlayer.width") private var width = MiniPlayerLayout.defaultWidth
    /// The side it was last left on, where the next one appears.
    @AppStorage("miniPlayer.corner") private var corner: MiniPlayerLayout.Corner = .bottomTrailing
    @State private var dragStart: CGPoint?
    @State private var isClosing = false
    /// Resets when the system cancels the drag too, unlike `onEnded`.
    @GestureState private var isDragging = false
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        GeometryReader { geo in
            if playerState.isVideoFloating {
                let frame = frame(in: geo.size)
                MiniPlayerWindow()
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
                    .gesture(dragGesture(in: geo))
                    .simultaneousGesture(pinchGesture)
                    .onAppear {
                        dragStart = nil
                        isClosing = false
                    }
                    .onChange(of: isDragging) { _, dragging in
                        guard !dragging else { return }
                        dragStart = nil
                        if !isClosing { keepOnScreen(in: geo.size) }
                    }
                    .onChange(of: width) { keepOnScreen(in: geo.size) }
                    // Out: stays until the watch page has taken the video over.
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
        }
        .animation(AppMotion.standard, value: playerState.isVideoFloating)
    }

    private func frame(in container: CGSize) -> CGRect {
        let range = MiniPlayerLayout.widthRange
        var frame = MiniPlayerLayout.frame(
            corner: corner, width: min(max(width * pinch, range.lowerBound), range.upperBound), in: container)
        if let origin = playerState.miniPlayerOrigin { frame.origin = origin }
        return frame
    }

    /// After a cancelled drag or a pinch. Does nothing when the window already fits.
    private func keepOnScreen(in container: CGSize) {
        guard playerState.isVideoFloating, playerState.miniPlayerOrigin != nil else { return }
        let origin = MiniPlayerLayout.resting(frame(in: container), in: container)
        guard origin != playerState.miniPlayerOrigin else { return }
        withAnimation(AppMotion.settle) { playerState.miniPlayerOrigin = origin }
    }

    /// Tap-to-expand lives in here, not in onTapGesture: the window follows the
    /// finger, so a SwiftUI tap also fired at the end of every drag and reopened the
    /// watch page instead of leaving the window where it was dropped.
    private func dragGesture(in geo: GeometryProxy) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isDragging) { _, state, _ in state = true }
            .onChanged { value in
                let start = dragStart ?? frame(in: geo.size).origin
                dragStart = start
                let origin = CGPoint(x: start.x + value.translation.width, y: start.y + value.translation.height)
                withAnimation(AppMotion.follow) { playerState.miniPlayerOrigin = origin }
            }
            .onEnded { value in
                let frame = frame(in: geo.size)
                switch MiniPlayerLayout.release(
                    at: frame, translation: value.translation, velocity: value.velocity, in: geo.size,
                    bottomInset: geo.safeAreaInsets.bottom)
                {
                case .tap:
                    playerState.expand()
                case .place(let origin):
                    withAnimation(AppMotion.settle) { playerState.miniPlayerOrigin = origin }
                    // After the origin: until it is set, the corner decides where the window is.
                    corner = origin.x + frame.width / 2 < geo.size.width / 2 ? .bottomLeading : .bottomTrailing
                case .close(let way):
                    isClosing = true
                    withAnimation(AppMotion.settle) {
                        playerState.miniPlayerOrigin = CGPoint(
                            x: frame.minX + way.dx * geo.size.width, y: frame.minY + way.dy * geo.size.width)
                    } completion: {
                        playerState.stop()
                    }
                }
            }
    }

    private var pinchGesture: some Gesture {
        MagnifyGesture()
            .updating($pinch) { value, state, _ in state = value.magnification }
            .onEnded { value in
                let range = MiniPlayerLayout.widthRange
                width = min(max(width * value.magnification, range.lowerBound), range.upperBound)
            }
    }
}

// MARK: - MiniPlayerWindow

/// The window's content. Its own view, so a playback tick redraws only the progress line
/// and not the window being dragged.
private struct MiniPlayerWindow: View {
    @Environment(PlayerStateStore.self) private var playerState
    /// The shadow and the progress line fade in: the watch page's player has neither.
    @State private var isSettled = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: MiniPlayerLayout.cornerRadius, style: .continuous)
        MiniPlayerLayerView(hostView: playerState.playerHostView)
            .overlay(alignment: .bottom) {
                MiniPlayerProgressLine(vm: playerState.vm).opacity(isSettled ? 1 : 0)
            }
            .clipShape(shape)
            .shadow(color: .black.opacity(isSettled ? 0.3 : 0), radius: 16, y: 6)
            .contentShape(shape)
            .onAppear { withAnimation(AppMotion.standard) { isSettled = true } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(playerState.playingVideo?.title ?? "Mini player")
            .accessibilityHint("Opens the video")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { playerState.expand() }
            .accessibilityAction(named: "Close") { playerState.stop() }
            .accessibilityIdentifier("miniPlayer.bar")
    }
}

private struct MiniPlayerProgressLine: View {
    let vm: PlaybackViewModel

    var body: some View {
        if vm.duration > 0 {
            GeometryReader { bar in
                Color.red.frame(width: bar.size.width * min(vm.currentTime / vm.duration, 1))
            }
            .frame(height: 2)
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
        // As on the watch page, so the picture does not jump when the window takes over.
        hostView.videoGravity = .resizeAspect
        hostView.translatesAutoresizingMaskIntoConstraints = false
        // UIKit removes the dismissed cover in a later commit than this move. Until then the
        // black behind its player covered this window, for a frame.
        let cover = sequence(first: hostView as UIResponder, next: \.next)
            .first { $0 is LandscapeAwareHostingController }
        (cover as? UIViewController)?.view.isHidden = true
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
