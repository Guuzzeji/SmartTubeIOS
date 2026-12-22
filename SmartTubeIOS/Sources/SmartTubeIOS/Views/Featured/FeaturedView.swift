import SmartTubeIOSCore
import SwiftUI

// MARK: - FeaturedView
//
// Signed in: the Home rows (FEwhat_to_watch) as one flat list. Signed out: the
// view model's "popular" search fallback, with no sign-in prompt. Backed by the
// app-wide BrowseViewModel, which stays on `.home` (it also feeds the widget).

struct FeaturedView: View {
    @Environment(BrowseViewModel.self) private var vm

    var body: some View {
        BrowseFeedList(vm: vm, accessibilityID: AccessibilityID.Feed.featured)
            .navigationTitle("Featured")
            .task {
                if vm.videoGroups.isEmpty, !vm.isLoading { vm.loadContent(source: "featured") }
            }
    }
}
