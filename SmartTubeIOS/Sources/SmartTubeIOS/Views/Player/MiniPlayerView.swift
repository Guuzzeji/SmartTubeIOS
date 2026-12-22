import AVFoundation
import SmartTubeIOSCore
import SwiftUI
import UIKit

// MARK: - MiniPlayerView

/// Content of the tab bar's bottom accessory while the AVPlayer video is minimized:
/// a live 16:9 thumbnail (the shared PersistentPlayerHostView), the title, play/pause
/// and close. The system draws the glass capsule around it. Tapping reopens the watch page.
struct MiniPlayerView: View {
    @Environment(PlayerStateStore.self) private var playerState

    var body: some View {
        HStack(spacing: 12) {
            MiniPlayerLayerView(hostView: playerState.playerHostView)
                .frame(width: 56, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .accessibilityHidden(true)

            Text(playerState.playingVideo?.title ?? "")
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("miniPlayer.titleLabel")

            Button {
                playerState.vm.togglePlayPause()
            } label: {
                Image(systemName: playerState.vm.isPlaying ? AppSymbol.pause : AppSymbol.play)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(playerState.vm.isPlaying ? "Pause" : "Play")
            .accessibilityIdentifier("miniPlayer.playPauseButton")

            Button {
                playerState.stop()
            } label: {
                Image(systemName: AppSymbol.xmark)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Close")
            .accessibilityIdentifier("miniPlayer.closeButton")
        }
        .buttonStyle(.plain)
        .font(.body.weight(.medium))
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .contentShape(Rectangle())
        .onTapGesture { playerState.expand() }
        // Keep child buttons individually discoverable by XCTest despite the bar's own tap.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("miniPlayer.bar")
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
