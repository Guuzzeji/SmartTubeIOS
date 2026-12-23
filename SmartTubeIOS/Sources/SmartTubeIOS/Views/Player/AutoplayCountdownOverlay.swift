import SmartTubeIOSCore
import SwiftUI

// MARK: - AutoplayCountdownOverlay
//
// Over the ended video while the autoplay countdown runs (inline and full screen): what
// plays next, Cancel, and Play now inside a ring that empties as the seconds run out.

struct AutoplayCountdownOverlay: View {
    let vm: PlaybackViewModel
    let left: Int

    var body: some View {
        let total = max(vm.settings.autoplayDelay, 1)
        ZStack {
            Color.black.opacity(0.6)
            VStack(spacing: 12) {
                VStack(spacing: 4) {
                    Text(vm.isAutoplayHeld ? "Waiting while you read" : "Up next in \(left)")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .contentTransition(.numericText(countsDown: true))
                        .monospacedDigit()
                    // Shuffle and the queue pick their own next video; only the first
                    // recommendation is known in advance.
                    if !vm.settings.shuffleEnabled, vm.currentVideo?.playlistId != CurrentQueueStore.playlistID,
                        let next = vm.relatedVideos.first
                    {
                        Text(next.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 32)
                HStack(spacing: 20) {
                    // Same 56 pt glass circle as Play now.
                    Button {
                        vm.cancelAutoplayCountdown()
                    } label: {
                        Image(systemName: AppSymbol.xmark)
                            .font(.title2)
                            .foregroundStyle(.white)
                            .frame(width: 56, height: 56)
                            .glassEffect(PlayerControlsOverlay.glass, in: .circle)
                            .contentShape(.circle)
                    }
                    .accessibilityLabel("Cancel")
                    Button {
                        vm.playNextNow()
                    } label: {
                        Image(systemName: AppSymbol.play)
                            .font(.title2)
                            .foregroundStyle(.white)
                            .frame(width: 56, height: 56)
                            .glassEffect(PlayerControlsOverlay.glass, in: .circle)
                            .contentShape(.circle)
                            .overlay {
                                Circle()
                                    .trim(from: 0, to: CGFloat(left) / CGFloat(total))
                                    .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                    .padding(-5)
                            }
                    }
                    .accessibilityLabel("Play next video now")
                }
            }
        }
        // One second per step, so the ring drains smoothly between ticks.
        .animation(.linear(duration: 1), value: left)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Player.autoplayCountdown)
    }
}
