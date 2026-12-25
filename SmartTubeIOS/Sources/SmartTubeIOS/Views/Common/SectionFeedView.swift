import SmartTubeIOSCore
import SwiftUI

// MARK: - SectionFeedView
//
// A BrowseFeedList over its own BrowseViewModel pinned to one section (Subscriptions,
// History, Watch later, Playlists). Reloads when the account changes.

struct SectionFeedView: View {
    let title: String
    let accessibilityID: String
    let empty: FeedEmptyState.Content
    var showsSearchShortcut = false
    /// Tab root: large title in the bar row plus the account button (`tabRootHeader`).
    var isTabRoot = false

    @State private var vm: BrowseViewModel
    /// Token the feed was last loaded for; `.none` until the first load. Keeps tab
    /// switches and back navigation (which re-run `.task`) from reloading the list.
    @State private var loadedToken: String?? = .none
    /// Rows' toasts, shown here so a removed Watch later row's toast stays (QA-098).
    @State private var toast: String?
    @Environment(AuthService.self) private var auth
    @Environment(SettingsStore.self) private var store

    init(
        _ section: BrowseSection.SectionType, title: String, accessibilityID: String, api: InnerTubeAPI,
        empty: FeedEmptyState.Content, showsSearchShortcut: Bool = false, isTabRoot: Bool = false
    ) {
        self.title = title
        self.accessibilityID = accessibilityID
        self.empty = empty
        self.showsSearchShortcut = showsSearchShortcut
        self.isTabRoot = isTabRoot
        _vm = State(initialValue: BrowseViewModel(api: api, initialSection: BrowseSection(type: section)))
    }

    var body: some View {
        BrowseFeedList(vm: vm, accessibilityID: accessibilityID, empty: empty, showsSearchShortcut: showsSearchShortcut)
            .navigationTitle(title)
            .tabRootHeader(isTabRoot ? title : nil)
            .environment(\.hostToast, $toast)
            .toast(message: $toast)
            .task(id: auth.accessToken) {
                guard loadedToken != .some(auth.accessToken) else { return }
                loadedToken = .some(auth.accessToken)
                vm.setSettingsProvider(store)
                vm.updateHistoryEnabled(store.settings.historyState == .enabled)
                await vm.updateAuthToken(auth.accessToken)
                // A token reloads by itself; signed out, load the local (device) content.
                if auth.accessToken == nil { vm.loadContent(refresh: true, source: "signedOut") }
            }
    }
}
