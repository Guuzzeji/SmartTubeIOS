import SwiftUI

// MARK: - VideoFeedSkeleton
//
// Stand-ins for video cards while a feed's first page loads, shaped like VideoRow's
// `.card`, with a light sweep across them. Used in place of a spinner wherever a list
// of thumbnails is coming.

struct VideoFeedSkeleton: View {
    /// More than a screen's worth; the rest is clipped.
    var count = 4

    var body: some View {
        // In an overlay, so the taller-than-a-screen stack starts at the top instead
        // of growing the frame and being centered.
        Color.clear
            .overlay(alignment: .top) {
                VStack(spacing: 32) {
                    ForEach(0..<count, id: \.self) { _ in VideoCardSkeleton() }
                }
                .padding(.top, 8)
            }
            .clipped()
            .shimmer()
            .accessibilityElement()
            .accessibilityLabel("Loading")
            .transition(.blurReplace)
    }
}

/// One card: 16:9 thumbnail, avatar and two text lines.
struct VideoCardSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RoundedRectangle(cornerRadius: VideoThumbnail.cardCornerRadius, style: .continuous)
                .aspectRatio(16 / 9, contentMode: .fit)
            HStack(alignment: .top, spacing: 12) {
                Circle().frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 8) {
                    Capsule().frame(height: 12)
                    Capsule().frame(width: 160, height: 10)
                }
                .padding(.top, 4)
                .padding(.trailing, 44)
            }
        }
        .foregroundStyle(Color(.secondarySystemFill))
        .padding(.horizontal, 16)
        // Full height, so the 16:9 thumbnail takes the full width even when a screen-
        // filling stack squeezes the cards.
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Shimmer

extension View {
    /// A highlight sweeping left to right across the view's own shapes, every 1.4 s.
    /// Still under Reduce Motion.
    func shimmer() -> some View { modifier(Shimmer()) }
}

private struct Shimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sweeping = false

    // One repeating animation, not a TimelineView: the body isn't rebuilt every frame,
    // which kept invalidating the accessibility tree and stalled UI-test snapshots.
    func body(content: Content) -> some View {
        content.overlay {
            GeometryReader { geo in
                let band = geo.size.width * 0.6
                LinearGradient(
                    colors: [.clear, .white.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing
                )
                .frame(width: band)
                .offset(x: sweeping ? geo.size.width : -band)
            }
            .opacity(reduceMotion ? 0 : 1)
            .mask(content)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) { sweeping = true }
            }
        }
    }
}
