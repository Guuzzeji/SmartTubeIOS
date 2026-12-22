import SmartTubeIOSCore
import SwiftUI

// MARK: - FeaturedView
//
// Signed in: the Home rows (FEwhat_to_watch) as one flat list. Signed out: the
// view model's topic-channel mix, with no sign-in prompt. The title shows only at the top. Backed by the
// app-wide BrowseViewModel, which stays on `.home` (it also feeds the widget).

struct FeaturedView: View {
    @Environment(BrowseViewModel.self) private var vm

    var body: some View {
        BrowseFeedList(vm: vm, accessibilityID: AccessibilityID.Feed.featured, showsBarOnlyAtTop: true)
            .compactTabTitle("Featured")
            .task {
                if vm.videoGroups.isEmpty, !vm.isLoading { vm.loadContent(source: "featured") }
            }
    }
}
