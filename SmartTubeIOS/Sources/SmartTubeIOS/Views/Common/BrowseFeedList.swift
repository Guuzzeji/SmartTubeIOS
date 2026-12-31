import SmartTubeIOSCore
import SwiftUI

// MARK: - BrowseFeedList
//
// One flat list of video cards over a BrowseViewModel section: pull to refresh, infinite
// scroll through the view model's continuation logic, and plain empty/error states.
// Playlist placeholders (Playlists section) push PlaylistView instead of playing.

struct BrowseFeedList: View {
    let vm: BrowseViewModel
    let accessibilityID: String
    var empty = FeedEmptyState.Content(title: "No videos yet", text: "", symbol: AppSymbol.playRectangle)
    /// Adds a Search button to the empty state (Subscriptions).
    var showsSearchShortcut = false
    /// Rows' toasts, shown here: a card's own toast sat over the card (QA-077) and a removed
    /// Watch later row took its toast with it (QA-098).
    @State private var toast: String?

    var body: some View {
        let videos = vm.videoGroups.flattenedUniqueVideos
        // A real container, not Group, so the swap below animates as one.
        ZStack {
            if videos.isEmpty {
                // Never loaded counts as loading: the first frame, before `.task` starts the
                // fetch, shows the skeleton, not "No videos yet" (QA-043).
                if vm.isLoading || (vm.loadedAt == nil && vm.error == nil && !vm.isAuthRequired) {
                    VideoFeedSkeleton()
                } else {
                    FeedEmptyState(
                        content: vm.error == nil ? empty : .loadFailed(),
                        showsSearchShortcut: showsSearchShortcut && vm.error == nil,
                        retry: vm.error == nil ? nil : { vm.loadContent(refresh: true, source: "retry") })
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 32) {
                        ForEach(videos) { video in
                            item(video)
                                .onAppear {
                                    if videos.suffix(FeedTuning.prefetchDistance).contains(where: { $0.id == video.id })
                                    {
                                        vm.loadMoreIfNeeded(lastVideo: video)
                                    }
                                }
                        }
                        if vm.isLoading {
                            VideoCardSkeleton().shimmer()
                        } else if vm.error != nil, let last = videos.last {
                            LoadMoreRetryFooter { vm.loadMoreIfNeeded(lastVideo: last) }
                        } else if vm.hasReachedEnd {
                            FeedEndFooter { vm.loadContent(refresh: true, source: "endRefresh") }
                        }
                    }
                    // Cards and playlist rows pad themselves.
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                    // Each new page dissolves in as the paging skeleton goes.
                    .animation(AppMotion.reveal, value: videos.count)
                }
                .accessibilityIdentifier(accessibilityID)
                .transition(.blurReplace)
            }
        }
        // The first page dissolves in over the skeleton.
        .animation(AppMotion.reveal, value: videos.isEmpty)
        .refreshable { vm.loadContent(refresh: true, keepContent: true, source: "pullToRefresh") }
        .environment(\.hostToast, $toast)
        .toast(message: $toast)
    }

    @ViewBuilder private func item(_ video: Video) -> some View {
        if video.playlistId == video.id {
            NavigationLink(value: PlaylistDestination(playlistId: video.id, title: video.title)) {
                VideoRowLabel(video: video)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
        } else {
            VideoRow(video: video, style: .card)
        }
    }
}

// MARK: - tabRootHeader

extension View {
    /// Tab roots (Featured, Popular, Subscriptions): native large title in the bar's own
    /// row (no empty band above it) and the account button top-right. The title scrolls
    /// away with the feed and the bar turns to glass with the scroll-edge fade. (A bar
    /// toggled on scroll changed the safe area mid-scroll and made the feed jump; a fixed
    /// toolbar title had no scroll-edge fade, so cards ran under the text.) nil: no-op.
    func tabRootHeader(_ title: String?) -> some View {
        modifier(TabRootHeader(title: title))
    }
}

private struct TabRootHeader: ViewModifier {
    let title: String?

    func body(content: Content) -> some View {
        if let title {
            content
                .navigationTitle(title)
                .toolbarTitleDisplayMode(.inlineLarge)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { AccountToolbarButton() }
                }
        } else {
            content
        }
    }
}

// MARK: - AccountToolbarButton

/// The signed-in account's avatar in the top-right of every tab root. Tap: switch
/// account or channel; signed out, sign in.
struct AccountToolbarButton: View {
    @Environment(AuthService.self) private var auth
    @State private var showSheet = false

    var body: some View {
        Button {
            showSheet = true
        } label: {
            if auth.isSignedIn {
                AvatarImage(url: auth.accountAvatarURL, name: auth.accountName, size: 30)
            } else {
                Image(systemName: AppSymbol.account)
            }
        }
        .accessibilityLabel(auth.accountName ?? "Sign in")
        .accessibilityIdentifier(AccessibilityID.Feed.accountButton)
        .sheet(isPresented: $showSheet) {
            if auth.isSignedIn {
                AccountSwitcherSheet()
            } else {
                SignInView()
            }
        }
    }
}

// MARK: - FeedEmptyState

/// Scrollable (so pull to refresh still works) empty state.
struct FeedEmptyState: View {
    struct Content {
        var title: String
        var text: String
        var symbol: String

        static func loadFailed(_ what: String = "videos") -> Content {
            Content(title: "Can't load \(what)", text: "Check your connection and try again", symbol: AppSymbol.offline)
        }
    }

    let content: Content
    var showsSearchShortcut = false
    /// Adds a Try again button (load failures).
    var retry: (() -> Void)?

    var body: some View {
        ScrollView {
            ContentUnavailableView {
                Label(content.title, systemImage: content.symbol)
            } description: {
                if !content.text.isEmpty { Text(content.text) }
            } actions: {
                if showsSearchShortcut {
                    Button("Find channels") {
                        NotificationCenter.default.post(name: .navigateToSearch, object: nil)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .accessibilityIdentifier(AccessibilityID.Feed.emptySearchButton)
                }
                if let retry {
                    Button("Try again", action: retry)
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .accessibilityIdentifier(AccessibilityID.Feed.retryButton)
                }
            }
            .containerRelativeFrame(.vertical)
        }
        .accessibilityIdentifier(AccessibilityID.Feed.emptyState)
    }
}

// MARK: - FeedEndFooter

/// End of signed-in Featured: the account's YouTube home has nothing more to show.
struct FeedEndFooter: View {
    let refresh: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Text("You're all caught up")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Refresh", action: refresh)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .accessibilityIdentifier(AccessibilityID.Feed.endRefreshButton)
        }
        .frame(maxWidth: .infinity)
        .padding(16)
    }
}

// MARK: - LoadMoreRetryFooter

/// End of a list whose next page failed to load: paging stops here until the user retries.
struct LoadMoreRetryFooter: View {
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Text("Can't load more")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Try again", action: retry)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .accessibilityIdentifier(AccessibilityID.Feed.retryButton)
        }
        .frame(maxWidth: .infinity)
        .padding(16)
    }
}
