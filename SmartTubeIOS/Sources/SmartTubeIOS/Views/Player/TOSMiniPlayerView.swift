import SmartTubeIOSCore
import SwiftUI
import WebKit

// MARK: - TOSMiniPlayerView
//
// Bottom-accessory content while the TOS player is minimized
// (TOSPlayerStateStore.presentation == .miniPlayer). Same layout as MiniPlayerView.
// The live thumbnail keeps the WKWebView attached to the window so playback continues.

struct TOSMiniPlayerView: View {
    @Environment(TOSPlayerStateStore.self) private var tosState

    private var isPlaying: Bool {
        tosState.vm?.playerState == .playing || tosState.vm?.playerState == .buffering
    }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                tosState.expand()
            } label: {
                HStack(spacing: 12) {
                    Group {
                        if let webView = tosState.vm?.webView {
                            TOSMiniPlayerLayerView(webView: webView)
                        } else {
                            ThumbnailFillView(primaryURL: tosState.currentVideo?.thumbnailURL)
                        }
                    }
                    .frame(width: 56, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .accessibilityHidden(true)

                    Text(tosState.currentVideo?.title ?? "")
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("tosPlayer.miniPlayer.expandButton")

            Button {
                if isPlaying { tosState.vm?.pause() } else { tosState.vm?.play() }
            } label: {
                Image(systemName: isPlaying ? AppSymbol.pause : AppSymbol.play)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(isPlaying ? "Pause" : "Play")
            .accessibilityIdentifier("tosPlayer.miniPlayer.playPauseButton")

            Button {
                tosState.stop()
            } label: {
                Image(systemName: AppSymbol.xmark)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Close")
            .accessibilityIdentifier("tosPlayer.miniPlayer.closeButton")
        }
        .buttonStyle(.plain)
        .font(.body.weight(.medium))
        .padding(.leading, 12)
        .padding(.trailing, 4)
        // Keeps each child button individually discoverable by XCUITest.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tosPlayer.miniPlayerBar")
    }
}

// MARK: - TOSMiniPlayerLayerView

/// UIViewRepresentable that hosts the TOS player's WKWebView as a live thumbnail.
/// UIView.addSubview transplants the webView from the full-screen
/// YouTubeWebPlayerView's container automatically — no explicit removeFromSuperview
/// needed. Keeping the webView attached to the window keeps the embedded YouTube
/// <video> element's document.visibilityState == 'visible', so playback continues
/// while minimized. Mirrors MiniPlayerLayerView's transplant pattern for AVPlayer.
private struct TOSMiniPlayerLayerView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        container.clipsToBounds = true
        attach(to: container)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if webView.superview !== uiView {
            attach(to: uiView)
        }
    }

    private func attach(to container: UIView) {
        // Disable interaction so taps fall through to the SwiftUI buttons
        // (expand / play-pause / close) overlaying this view, rather than being
        // captured by YouTube's native player controls inside the WKWebView.
        webView.isUserInteractionEnabled = false
        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
    }
}
