import OSLog
import SmartTubeIOSCore
import SwiftUI

private let rootLog = Logger(subsystem: "com.void.unctube.app", category: "RootView")

// MARK: - RootView
//
// The app shell: five tabs (Featured, Popular, Subscriptions, Account, Search), each
// with its own NavigationStack, the floating mini player (MiniPlayerView) over them,
// and the full-screen covers that host the watch page (AVPlayer) or the TOS player.

public struct RootView: View {
    public init() {}

    public var body: some View {
        MainTabView()
            .overlay { BootView() }
    }
}

// MARK: - AppTab

enum AppTab: String, Hashable {
    case featured, popular, subscriptions, account, search

    /// `--uitesting-tab=<name>` opens the app on that tab (UI tests, screenshots).
    static var launchTab: AppTab {
        ProcessInfo.processInfo.arguments
            .first { $0.hasPrefix("--uitesting-tab=") }
            .flatMap { AppTab(rawValue: String($0.dropFirst("--uitesting-tab=".count))) } ?? .featured
    }
}

// MARK: - MainTabView

/// Tab bar glyph size; the avatar is drawn at this size so it matches the SF Symbols.
private let tabAvatarSize: CGFloat = 28

struct MainTabView: View {
    @Environment(SearchViewModel.self) private var searchVM
    @State private var selectedTab: AppTab = .launchTab
    @State private var paths: [AppTab: NavigationPath] = [:]
    @Environment(\.innerTubeAPI) private var api
    @Environment(PlayerStateStore.self) private var playerState
    @Environment(TOSPlayerStateStore.self) private var tosState
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(BrowseViewModel.self) private var browseVM
    @Environment(AuthService.self) private var auth
    /// Signed-in avatar for the Account tab; the tab bar only renders `Image`, not `AsyncImage`.
    @State private var accountAvatar: UIImage?

    var body: some View {
        // Read these in body so SwiftUI's @Observable tracker registers the dependency.
        // If only accessed inside the Binding.get closure, changes won't trigger a body re-render
        // and updateUIViewController won't be called, so the cover never dismisses.
        let fullScreenVideo: Video? = playerState.presentation == .watchPage ? playerState.currentVideo : nil
        let _ = rootLog.notice(
            "[MainTabView] body re-render — presentation=\(String(describing: playerState.presentation)) fullScreenVideo=\(fullScreenVideo?.id ?? "nil")"
        )
        let fullScreenBinding = Binding<Video?>(
            get: { fullScreenVideo },
            set: { newValue in
                // Only minimize when the cover is dismissed while still .watchPage. If
                // stop() already moved us to .hidden, the async onDismiss callback must
                // not resurrect the mini player.
                guard newValue == nil, playerState.presentation == .watchPage else { return }
                playerState.minimize()
            }
        )
        // TOS full-screen cover binding — mirrors the AVPlayer binding above.
        let tosFullScreenVideo: Video? = tosState.presentation == .fullScreen ? tosState.currentVideo : nil
        let tosFullScreenBinding = Binding<Video?>(
            get: { tosFullScreenVideo },
            set: { newValue in
                guard newValue == nil, tosState.presentation == .fullScreen else { return }
                tosState.minimize()
            }
        )
        // Re-tapping Search at its root clears the query, back to Browse/Recent (QA-027).
        let tabSelection = Binding<AppTab>(
            get: { selectedTab },
            set: { tab in
                if tab == .search, selectedTab == .search, paths[.search]?.isEmpty ?? true { searchVM.query = "" }
                selectedTab = tab
            }
        )
        // Icon-only tabs: the names live on as VoiceOver labels.
        TabView(selection: tabSelection) {
            // No `.search` role: one pill when the bar minimizes, not a tab pill plus a
            // search button. The search field sits under the Search title.
            Tab(value: AppTab.search) {
                stack(.search) { SearchView() }
            } label: {
                Image(systemName: AppSymbol.search)
                    .accessibilityLabel("Search")
                    .accessibilityIdentifier(AccessibilityID.Tab.search)
            }
            Tab(value: AppTab.account) {
                stack(.account) { AccountView() }
            } label: {
                (accountAvatar.map { Image(uiImage: $0) } ?? Image(systemName: AppSymbol.account))
                    .accessibilityLabel("Account")
                    .accessibilityIdentifier(AccessibilityID.Tab.account)
            }
            Tab(value: AppTab.subscriptions) {
                stack(.subscriptions) { SubscriptionsView() }
            } label: {
                Image(systemName: AppSymbol.subscriptions)
                    .accessibilityLabel("Subscriptions")
                    .accessibilityIdentifier(AccessibilityID.Tab.subscriptions)
            }
            Tab(value: AppTab.popular) {
                stack(.popular) { PopularView(api: api) }
            } label: {
                Image(systemName: AppSymbol.popular)
                    .accessibilityLabel("Popular")
                    .accessibilityIdentifier(AccessibilityID.Tab.popular)
            }
            Tab(value: AppTab.featured) {
                stack(.featured) { FeaturedView() }
            } label: {
                Image(systemName: AppSymbol.featured)
                    .accessibilityLabel("Featured")
                    .accessibilityIdentifier(AccessibilityID.Tab.featured)
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .task(id: auth.isSignedIn ? auth.accountAvatarURL : nil) {
            accountAvatar = await Self.circularAvatar(from: auth.isSignedIn ? auth.accountAvatarURL : nil)
        }
        // ponytail: the minimized bar pins to the leading edge with no API to move it;
        // mirroring the TabView puts it bottom-right for the thumb. Tabs are declared
        // in reverse so they still read left to right, and each tab's content and the
        // accessory reset to left-to-right. Drop this when SwiftUI exposes alignment.
        .environment(\.layoutDirection, .rightToLeft)
        .overlay { MiniPlayerView() }
        .modifier(MiniPlayerAccessory())
        .onChange(of: playerState.allowsPiP) { playerState.updatePiP() }
        .onReceive(NotificationCenter.default.publisher(for: .navigateToSearch)) { _ in
            selectedTab = .search
        }
        .onReceive(NotificationCenter.default.publisher(for: .activeChannelDidChange)) { _ in
            selectedTab = .featured
        }
        // Context menus, the watch page and channel deep links all post .openChannel;
        // only the selected tab's stack pushes it.
        .onReceive(NotificationCenter.default.publisher(for: .openChannel)) { note in
            guard let channelId = note.userInfo?["channelId"] as? String, !channelId.isEmpty else { return }
            paths[selectedTab, default: NavigationPath()].append(ChannelDestination(channelId: channelId))
        }
        .landscapePlayerCover(item: fullScreenBinding, dismissStore: playerState) { video in
            WatchView(video: video, startsMinimized: playerState.isExpanding, opensFrom: playerState.miniPlayerOrigin)
        }
        // TOS player full-screen cover. TOSPlayerView reads tosState from the environment
        // so the WKWebView created by TOSPlayerStateStore.play(video:api:) is reused here.
        // TOS is the last resort (ADR-0010): fatal embed errors show an error state and
        // never route back to AVPlayer.
        .landscapePlayerCover(item: tosFullScreenBinding, dismissStore: tosState) { video in
            TOSPlayerView(video: video, api: api)
        }
        .onChange(of: browseVM.deepLinkedVideo) { _, video in
            guard let video else { return }
            playerRouter.open(video: video, api: api)
            browseVM.deepLinkedVideo = nil
        }
        // UI-testing only: invisible button that re-opens the deeplink video in the
        // same session after stop() so testSecondOpenAfterStopPlays can verify the fix.
        // Uses the same browseVM.deepLinkedVideo path as the production deeplink, so
        // the full playerRouter.open() code path is exercised.
        .overlay(alignment: .bottomLeading) {
            let isUITesting = ProcessInfo.processInfo.arguments.contains("--uitesting")
            let deeplinkArg = ProcessInfo.processInfo.arguments
                .first(where: { $0.hasPrefix("--uitesting-deeplink-video=") })
            let deeplinkID: String? =
                deeplinkArg.map {
                    let id = String($0.dropFirst("--uitesting-deeplink-video=".count))
                    return id.isEmpty ? nil : id
                } ?? nil
            if isUITesting, let id = deeplinkID,
                playerState.presentation == .hidden, tosState.presentation == .hidden
            {
                Button {
                    browseVM.deepLinkedVideo = Video(id: id, title: "", channelTitle: "")
                } label: {
                    Color.clear.frame(width: 44, height: 44)
                }
                .accessibilityIdentifier("uitesting.reopenDeeplinkVideoButton")
            }
        }
    }

    /// One NavigationStack per tab, with the destinations every list can push.
    private func stack(_ tab: AppTab, @ViewBuilder root: () -> some View) -> some View {
        NavigationStack(
            path: Binding(
                get: { paths[tab, default: NavigationPath()] },
                set: { paths[tab] = $0 }
            )
        ) {
            root()
                .navigationDestination(for: ChannelDestination.self) { ChannelView(channelId: $0.channelId, api: api) }
                .navigationDestination(for: PlaylistDestination.self) {
                    PlaylistView(playlistId: $0.playlistId, playlistTitle: $0.title, api: api)
                }
        }
        // Undo the TabView's mirroring (see body) for the stack and its navigation bar.
        .environment(\.layoutDirection, .leftToRight)
    }

    /// Downloads the avatar and clips it to a circle at tab-glyph size. `nil` on any failure,
    /// so the tab falls back to the person symbol.
    nonisolated private static func circularAvatar(from url: URL?) async -> UIImage? {
        guard let url, let (data, _) = try? await URLSession.shared.data(from: url),
            let source = UIImage(data: data)
        else { return nil }
        let size = CGSize(width: tabAvatarSize, height: tabAvatarSize)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).addClip()
            source.draw(in: CGRect(origin: .zero, size: size))
        }
        // The tab bar templates every glyph; `.alwaysOriginal` on the UIImage keeps the photo.
        .withRenderingMode(.alwaysOriginal)
    }
}

// MARK: - MiniPlayerAccessory

/// Shows the mini player in the tab bar's bottom accessory while audio-only playback or the
/// TOS fallback is minimized. A video floats in MiniPlayerView instead. The two players are
/// mutually exclusive, so at most one bar shows.
private struct MiniPlayerAccessory: ViewModifier {
    @Environment(TOSPlayerStateStore.self) private var tosState
    @Environment(PlayerStateStore.self) private var playerState

    private var isMinimized: Bool { tosState.presentation == .miniPlayer || playerState.isAudioDocked }

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: isMinimized) { bar }
        } else {
            // ponytail: iOS 26.0 can't hide the accessory, so it stays as an empty
            // capsule while nothing plays; drop this branch once 26.1 is the minimum.
            content.tabViewBottomAccessory { bar }
        }
    }

    @ViewBuilder private var bar: some View {
        if tosState.presentation == .miniPlayer {
            TOSMiniPlayerView().environment(\.layoutDirection, .leftToRight)
        } else if playerState.isAudioDocked {
            AudioMiniPlayerView().environment(\.layoutDirection, .leftToRight)
        }
    }
}
