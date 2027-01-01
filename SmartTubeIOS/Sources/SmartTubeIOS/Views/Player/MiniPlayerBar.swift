import SmartTubeIOSCore
import SwiftUI

// MARK: - MiniPlayerBar

/// The minimized player docked to the tab bar (its bottom accessory): artwork, title,
/// play/pause and close. Tap it to reopen the player.
struct MiniPlayerBar<Artwork: View>: View {
    /// Prefix of the accessibility identifiers.
    let id: String
    let title: String
    var subtitle = ""
    let isPlaying: Bool
    let onExpand: () -> Void
    let onPlayPause: () -> Void
    let onClose: () -> Void
    @ViewBuilder let artwork: Artwork

    /// `.inline` while the tab bar is minimized: there is only room for the title and play/pause.
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onExpand) {
                HStack(spacing: 12) {
                    artwork
                        .frame(width: 56, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title)
                            .font(.subheadline.weight(.medium))
                        if !subtitle.isEmpty, placement != .inline {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .accessibilityHint("Opens the video")
            .accessibilityIdentifier(AccessibilityID.MiniPlayerBar.expandButton(id))

            Button(action: onPlayPause) {
                Image(systemName: isPlaying ? AppSymbol.pause : AppSymbol.play)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(isPlaying ? "Pause" : "Play")
            .accessibilityIdentifier(AccessibilityID.MiniPlayerBar.playPauseButton(id))

            if placement != .inline {
                Button(action: onClose) {
                    Image(systemName: AppSymbol.xmark)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Close")
                .accessibilityIdentifier(AccessibilityID.MiniPlayerBar.closeButton(id))
            }
        }
        .buttonStyle(.plain)
        .font(.body.weight(.medium))
        .padding(.leading, 12)
        .padding(.trailing, 4)
        // Keeps each child button individually discoverable by XCUITest.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.MiniPlayerBar.bar(id))
    }
}

// MARK: - AudioMiniPlayerView

/// Audio-only playback while minimized. There is no picture to float over the app, so it
/// docks to the tab bar.
struct AudioMiniPlayerView: View {
    @Environment(PlayerStateStore.self) private var playerState

    var body: some View {
        let vm = playerState.vm
        let video = vm.playerInfo?.video ?? playerState.playingVideo
        MiniPlayerBar(
            id: "audioPlayer",
            title: video?.title ?? "",
            subtitle: video?.channelTitle ?? "",
            isPlaying: vm.isPlaying,
            onExpand: { playerState.expand() },
            onPlayPause: { vm.togglePlayPause() },
            onClose: { playerState.stop() },
            artwork: {
                ThumbnailFillView(primaryURL: video?.thumbnailURL)
                    .id(video?.id)
            }
        )
    }
}
