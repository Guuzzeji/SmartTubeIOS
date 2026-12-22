import SmartTubeIOSCore
import SwiftUI

// MARK: - PopularView
//
// "Most viewed" from the 2011 app: one list per category, switched by a segmented
// control. Each category is a BrowseViewModel section (fetchMusic/Gaming/Live/Sports).

struct PopularView: View {
    static let categories: [BrowseSection.SectionType] = [.music, .gaming, .live, .sports]

    @State private var vm: BrowseViewModel
    @State private var category: BrowseSection.SectionType = Self.categories[0]

    init(api: InnerTubeAPI) {
        _vm = State(initialValue: BrowseViewModel(api: api, initialSection: BrowseSection(type: Self.categories[0])))
    }

    var body: some View {
        BrowseFeedList(vm: vm, accessibilityID: AccessibilityID.Feed.popular)
            .navigationTitle("Popular")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // The segments replace the title; the tab bar already says Popular.
                ToolbarItem(placement: .principal) {
                    Picker("Category", selection: $category) {
                        ForEach(Self.categories, id: \.self) { Text($0.defaultTitle).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                    .accessibilityIdentifier(AccessibilityID.Feed.popularPicker)
                }
            }
            .onChange(of: category) { _, type in vm.select(section: BrowseSection(type: type)) }
            .task {
                if vm.videoGroups.isEmpty, !vm.isLoading { vm.loadContent(source: "popular") }
            }
    }
}
