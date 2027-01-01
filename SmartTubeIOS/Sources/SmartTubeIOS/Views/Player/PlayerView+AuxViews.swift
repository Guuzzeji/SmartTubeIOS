import AVFoundation
import AVKit
import SmartTubeIOSCore
import SwiftUI
import UIKit

// MARK: - Self-contained auxiliary views used by PlayerView
//
// Extracted from PlayerView.swift to keep that file under 1 000 lines.

// MARK: - CommentRowView

struct CommentRowView: View {
    let comment: Comment
    /// 36 for a comment, smaller for a reply so the thread reads as one.
    var avatarSize: CGFloat = 36

    /// Avatar to text; `CommentsListView` indents replies by avatar plus this gap.
    static let avatarGap: CGFloat = 12

    var body: some View {
        HStack(alignment: .top, spacing: Self.avatarGap) {
            AvatarImage(url: comment.authorAvatarURL, name: comment.author, size: avatarSize)

            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(comment.author)
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                        Text(comment.publishedTime)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    // Sticker-only replies carry no text.
                    if !comment.text.isEmpty {
                        Text(timestampLinkedAttributedString(comment.text))
                            .font(.subheadline)
                    }
                }
                if !comment.likeCount.isEmpty {
                    Label(comment.likeCount, systemImage: AppSymbol.thumbsUp)
                        .font(.footnote.weight(.medium).monospacedDigit())
                        .labelStyle(CommentLikeLabelStyle())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func timestampLinkedAttributedString(_ text: String) -> AttributedString {
        var attributed = AttributedString(text)
        for (range, seconds) in findTimestamps(in: text) {
            guard let attrRange = Range(range, in: attributed) else { continue }
            attributed[attrRange].link = URL(string: "smarttube://seek/\(Int(seconds))")
        }
        return attributed
    }
}

/// Icon and count 4 apart; the default label gap is wider than the count itself.
private struct CommentLikeLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            configuration.title
        }
    }
}

// MARK: - EndCardOverlay

/// Positions YouTube end-screen cards absolutely within the player bounds.
/// Cards are shown only during their `startMs…endMs` window and dismissed when
/// the controls overlay is visible (consistent with official YouTube behaviour).
struct EndCardOverlay: View {
    let cards: [EndCard]
    let currentTime: TimeInterval
    let onSelect: (EndCard) -> Void

    private var visibleCards: [EndCard] {
        let ms = Int(currentTime * 1000)
        return cards.filter { $0.style == .video && $0.videoId != nil && ms >= $0.startMs && ms <= $0.endMs }
    }

    var body: some View {
        // Self-sizing via an internal GeometryReader avoids passing geo.size from the
        // outer player GeometryReader. Passing geo.size directly and then setting an
        // explicit .frame(width: geo.size.width, height: geo.size.height) here created
        // an AnimatableFrameAttribute that fed back into the outer GR during animations,
        // causing SIGSEGV/SIGBUS crashes at AttributeGraph recursion level 10.
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                ForEach(visibleCards) { card in
                    let cardWidth = card.width / 100 * proxy.size.width
                    let cardHeight = cardWidth / max(card.aspectRatio, 0.1)
                    let x = card.left / 100 * proxy.size.width
                    let y = card.top / 100 * proxy.size.height
                    EndCardButton(card: card, width: cardWidth, height: cardHeight, onSelect: onSelect)
                        .offset(x: x, y: y)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                        .animation(AppMotion.standard, value: visibleCards.count)
                }
            }
            .allowsHitTesting(!visibleCards.isEmpty)
        }
    }
}

struct EndCardButton: View {
    let card: EndCard
    let width: CGFloat
    let height: CGFloat
    let onSelect: (EndCard) -> Void

    var body: some View {
        Button {
            onSelect(card)
        } label: {
            ZStack(alignment: .bottom) {
                AsyncImage(url: card.thumbnailURL) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        Color.gray.opacity(0.4)
                    }
                }
                .frame(width: width, height: height)
                .clipped()

                if !card.title.isEmpty {
                    Text(card.title)
                        .font(.caption2)
                        .fontWeight(.semibold)
                        .lineLimit(2)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.black.opacity(0.65))
                }
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(.white.opacity(0.4), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.5), radius: 4, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("End card: \(card.title)")
    }
}

// MARK: - AppSettings.VideoGravityMode → AVLayerVideoGravity mapping

extension AppSettings.VideoGravityMode {
    var avGravity: AVLayerVideoGravity {
        self == .fill ? .resizeAspectFill : .resizeAspect
    }
}

// MARK: - AirPlayRoutePickerView

/// Wraps `AVRoutePickerView` (the iOS AirPlay button) in a SwiftUI-compatible view.
struct AirPlayRoutePickerView: UIViewRepresentable {
    /// Blue only while this player is on AirPlay. The picker decides by itself when to use
    /// `activeTintColor`, and it also did so for AirPods, so both tints get the same color.
    let isActive: Bool

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        // Set the identifier directly on the UIKit view so XCUITest can find it.
        // The SwiftUI `.accessibilityIdentifier()` modifier applies to the hosting
        // wrapper view, not to AVRoutePickerView itself.
        picker.accessibilityIdentifier = "player.airPlayButton"
        picker.isAccessibilityElement = true
        picker.accessibilityTraits = [.button]
        return picker
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        let color: UIColor = isActive ? .systemBlue : .white
        uiView.tintColor = color
        uiView.activeTintColor = color
    }
}
