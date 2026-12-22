import SmartTubeIOSCore
import SwiftUI

// MARK: - VideoGridSection

struct VideoGridSection: View {
    let videos: [Video]
    let onSelect: (Video) -> Void
    var loadMore: (() -> Void)? = nil

    @Environment(SettingsStore.self) private var store
    @Environment(\.isLandscapeLayout) private var isLandscapeLayout
    /// Rotated on every UIDevice orientation change so `.id(orientationToken)` forces
    /// SwiftUI to fully recreate the LazyVGrid, preventing hit-test/layout mismatches
    /// after rotation on iPad (GitHub issue #82 — wrong video tapped in landscape).
    @State private var orientationToken = UUID()

    var body: some View {
        let compact = store.settings.compactThumbnails
        if compact {
            LazyVStack(spacing: 0) {
                ForEach(videos) { video in

                    VideoCardView(video: video, compact: true)
                        .padding(.horizontal)
                        .padding(.vertical, 6)
                        .accessibilityIdentifier("video.card.\(video.id)")
                        .accessibilityValue(video.isShort ? "short" : "")
                        .onTapGesture { onSelect(video) }
                        .onAppear {
                            if video.id == videos.last?.id { loadMore?() }
                        }
                    Divider().padding(.horizontal)
                }
            }
        } else {
            LazyVGrid(
                columns: videoGridColumns(store.settings, landscape: isLandscapeLayout), spacing: videoGridRowSpacing
            ) {
                ForEach(videos) { video in
                    VideoCardView(video: video, compact: false)
                        .accessibilityIdentifier("video.card.\(video.id)")
                        .accessibilityValue(video.isShort ? "short" : "")
                        .onTapGesture { onSelect(video) }
                        .onAppear {
                            if video.id == videos.last?.id { loadMore?() }
                        }
                }
            }
            // Column count now follows isLandscapeLayout (set by a later layout pass than the
            // orientation notification, and also on iPad split-screen resizes), so reset the
            // grid's identity on that too — a column change without an identity reset is the
            // wrong-video-tapped-after-rotation bug (#82).
            .id("\(orientationToken)-\(isLandscapeLayout)")
            .padding(.horizontal)
            .padding(.vertical, 8)
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
                orientationToken = UUID()
            }
        }
    }
}

// MARK: - VideoRowSection

/// Horizontal scrolling shelf row — used for home feed shelves (layout == .row).
struct VideoRowSection: View {
    let videos: [Video]
    let onSelect: (Video) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: videoGridRowSpacing) {
                ForEach(videos) { video in
                    VideoCardView(video: video, compact: false)
                        .frame(width: 220)
                        .accessibilityIdentifier("video.card.\(video.id)")
                        .onTapGesture { onSelect(video) }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 4)
        }
    }
}
