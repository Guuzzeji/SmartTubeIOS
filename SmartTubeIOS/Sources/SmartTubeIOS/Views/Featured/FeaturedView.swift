import SmartTubeIOSCore
import SwiftUI

// MARK: - FeaturedView
//
// Signed in: the account's YouTube home as one flat, finite list (HomeFeed). Signed out: the
// view model's topic-channel mix, with no sign-in prompt. Backed by the
// app-wide BrowseViewModel, which stays on `.home` (it also feeds the widget).

struct FeaturedView: View {
    @Environment(BrowseViewModel.self) private var vm
    @Environment(AuthService.self) private var auth

    var body: some View {
        BrowseFeedList(vm: vm, accessibilityID: AccessibilityID.Feed.featured)
            .tabRootHeader("Featured")
            // Signed in, the first load comes from `updateAuthToken` once the token reaches
            // the API (at once, or after a launch-time refresh), so it is never fetched
            // signed out first and then again signed in.
            .task(id: auth.isSignedIn) {
                guard !auth.isSignedIn, vm.videoGroups.isEmpty, !vm.isLoading else { return }
                vm.loadContent(source: "featured")
            }
    }
}
