import SmartTubeIOSCore
import SwiftUI

// MARK: - PopularView
//
// "Most viewed" from the 2011 app: one list per category (Music, Gaming, Live, Sports).
// A chip row under the "Popular" title picks the category, and a horizontal drag on the
// feed pages to the next one, finger-tracked; the chips follow the drag. The lists sit
// directly in the stack (a paging TabView clipped the bar fade and
// the tab-bar minimize); the neighbour page is only mounted while a drag is in flight.
// Each category keeps its own view model so paging back is instant; they are built once
// on first appearance and rebuilt when the user signs in or out.

struct PopularView: View {
    static let categories: [BrowseSection.SectionType] = [.music, .gaming, .news, .live, .sports]

    let api: InnerTubeAPI
    @Environment(AuthService.self) private var auth
    @State private var vms: [BrowseSection.SectionType: BrowseViewModel] = [:]
    /// Sign-in state the view models were built for; nil before the first build.
    @State private var builtSignedIn: Bool?
    @State private var category: BrowseSection.SectionType = Self.categories[0]
    /// Page being revealed by the current drag, nil when idle or past either end.
    @State private var neighbor: BrowseSection.SectionType?
    /// Horizontal offset of the current page: the finger's translation, then animated
    /// to a full page width (commit) or back to zero (cancel).
    @State private var dragX: CGFloat = 0
    @State private var width: CGFloat = 1
    /// Selected chip: switches to the neighbour once the drag passes half way, so
    /// the chips announce the next section before the finger lifts.
    @State private var titled: BrowseSection.SectionType = Self.categories[0]

    var body: some View {
        ZStack {
            // ForEach keeps each page's identity, so the revealed page becomes the
            // current one without being rebuilt when the drag commits.
            ForEach(Self.categories, id: \.self) { type in
                if type == category || type == neighbor, let vm = vms[type] {
                    BrowseFeedList(vm: vm, accessibilityID: AccessibilityID.Feed.popular)
                        .offset(x: offset(for: type))
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = max($0, 1)
        }
        .gesture(HorizontalPan(onChanged: drag, onEnded: release, onCancelled: cancel))
        .accessibilityIdentifier(AccessibilityID.Feed.popularPager)
        // Native large title (it collapses to the inline bar on scroll, like Featured);
        // the header and account button sit here, not per page, so they stay put.
        .tabRootHeader("Popular")
        .safeAreaBar(edge: .top) { chips }
        .task(id: auth.accessToken != nil) {
            let signedIn = auth.accessToken != nil
            guard builtSignedIn != signedIn else { return }
            builtSignedIn = signedIn
            vms = Dictionary(
                uniqueKeysWithValues: Self.categories.map {
                    ($0, BrowseViewModel(api: api, initialSection: BrowseSection(type: $0)))
                })
            load(category)
        }
        .task(id: category) { load(category) }
    }

    /// One capsule per category, equal widths edge to edge; the selected one is filled.
    private var chips: some View {
        HStack(spacing: 8) {
            ForEach(Self.categories, id: \.self) { type in
                let selected = type == titled
                Button {
                    select(type)
                } label: {
                    Text(type.defaultTitle)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .foregroundStyle(selected ? Color(.systemBackground) : .primary)
                        .background(selected ? Color.primary : Color(.tertiarySystemFill), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(AccessibilityID.Feed.popularCategory(type.rawValue))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func select(_ type: BrowseSection.SectionType) {
        neighbor = nil
        dragX = 0
        titled = type
        category = type
    }

    /// 0 at rest, 1 when the neighbour page fully covers the screen.
    private var progress: CGFloat { min(abs(dragX) / width, 1) }

    private func offset(for type: BrowseSection.SectionType) -> CGFloat {
        type == category ? dragX : dragX + (dragX < 0 ? width : -width)
    }

    private func adjacent(_ delta: Int) -> BrowseSection.SectionType? {
        guard let index = Self.categories.firstIndex(of: category) else { return nil }
        let next = index + delta
        return Self.categories.indices.contains(next) ? Self.categories[next] : nil
    }

    private func load(_ type: BrowseSection.SectionType) {
        guard let vm = vms[type] else { return }
        if vm.videoGroups.isEmpty, !vm.isLoading { vm.loadContent(source: "popular") }
    }

    private func drag(_ dx: CGFloat) {
        let target = adjacent(dx < 0 ? 1 : -1)
        if neighbor != target {
            neighbor = target
            if let target { load(target) }
        }
        // Past either end the page only rubber-bands.
        dragX = target == nil ? dx / 4 : dx
        let ahead = progress > 0.5 ? (target ?? category) : category
        if titled != ahead { withAnimation(.smooth(duration: 0.2)) { titled = ahead } }
    }

    private func release(_ dx: CGFloat, velocity vx: CGFloat) {
        let fling = abs(dx) > 48 && abs(vx) > 800 && (vx < 0) == (dx < 0)
        guard let neighbor, abs(dx) > width / 3 || fling else { return cancel() }
        withAnimation(.smooth(duration: 0.25)) {
            dragX = dx < 0 ? -width : width
            titled = neighbor
        } completion: {
            category = neighbor
            self.neighbor = nil
            dragX = 0
        }
    }

    private func cancel() {
        withAnimation(.smooth(duration: 0.25)) {
            dragX = 0
            titled = category
        } completion: {
            neighbor = nil
        }
    }
}

// MARK: - HorizontalPan

/// A horizontal pan over the feed. UIKit, not DragGesture: when the pan begins it
/// cancels the touch on the card under the finger, so a drag never also plays the
/// video, and it refuses vertical movement so the feed keeps scrolling.
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    /// Live horizontal translation.
    let onChanged: (CGFloat) -> Void
    /// Final translation and velocity.
    let onEnded: (CGFloat, CGFloat) -> Void
    /// The system took the touch away (never commits a page).
    let onCancelled: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        // Hold the touch back from the card until the pan fails (a tap or a vertical
        // scroll), so a horizontal drag never also presses the card's play button.
        pan.delaysTouchesBegan = true
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let dx = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .changed: onChanged(dx)
        case .ended: onEnded(dx, recognizer.velocity(in: recognizer.view).x)
        case .cancelled, .failed: onCancelled()
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            // Translation, not velocity: velocity can still be zero here and a refused
            // pan hands the touch back to the card, which then plays the video.
            let t = pan.translation(in: pan.view)
            return abs(t.x) > abs(t.y) * 2
        }

        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            // Only the feed's scroll may keep going; the card's tap under the finger
            // must fail once the pan is recognized, or the drag also plays the video.
            other.view is UIScrollView
        }
    }
}
