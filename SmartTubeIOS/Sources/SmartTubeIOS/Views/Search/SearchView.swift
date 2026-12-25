import SmartTubeIOSCore
import SwiftUI

// MARK: - SearchView
//
// The search tab. Its own field in a top bar under the title, with the Filters button
// where the system search field would put Cancel (`.searchable` has no way to swap
// that button). Idle: recent searches and a browse grid. Typing: recent matches and
// live suggestions. Submitted: results.

public struct SearchView: View {
    @Environment(SearchViewModel.self) private var vm
    @Environment(\.innerTubeAPI) private var api
    @Environment(SettingsStore.self) private var store
    @State private var showFilterSheet = false
    /// Result rows' toasts (Favorite, Watch later), shown over the list, not the card.
    @State private var toast: String?
    @FocusState private var isSearchFocused: Bool
    @Environment(PlayerRouter.self) private var playerRouter

    public init() {}

    public var body: some View {
        // A VStack, not a Group: modifiers on a Group apply per branch, so switching
        // branches would rebuild the field and drop keyboard focus.
        VStack(spacing: 0) {
            // Not gated on focus: `isSearchFocused` never turns true for a field in
            // `.safeAreaBar`, so suggestions never showed (QA-026).
            if !vm.hasSubmitted, !vm.query.isEmpty {
                suggestions
            } else if vm.isLoading || !vm.results.isEmpty {
                VStack(spacing: 0) {
                    filterChipsRow
                    resultsView
                }
            } else if vm.hasSubmitted, vm.error != nil {
                FeedEmptyState(content: .loadFailed(), retry: { vm.search() })
            } else if vm.hasSubmitted, !vm.query.isEmpty {
                ContentUnavailableView.search(text: vm.query)
            } else {
                browseView
            }
        }
        // Results: no title, the field is the header and the list gets the room.
        .navigationTitle(showsResults ? "" : "Search")
        .toolbarVisibility(showsResults ? .hidden : .automatic, for: .navigationBar)
        .toolbarTitleDisplayMode(.inlineLarge)
        .safeAreaBar(edge: .top) { searchBar }
        .sheet(isPresented: $showFilterSheet) {
            SearchFilterSheet(current: vm.filter) { newFilter in
                vm.applyFilter(newFilter)
            }
        }
        .task(id: vm.query) { await vm.updateSuggestions(for: vm.query) }
    }

    private var showsResults: Bool { vm.isLoading || !vm.results.isEmpty }

    private var searchBar: some View {
        @Bindable var vm = vm
        return HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: AppSymbol.search)
                    .foregroundStyle(.secondary)
                TextField("Search YouTube", text: $vm.query)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .focused($isSearchFocused)
                    .onSubmit(submit)
                    .accessibilityIdentifier(AccessibilityID.Search.field)
                if !vm.query.isEmpty {
                    Button {
                        vm.query = ""
                        isSearchFocused = true
                    } label: {
                        Image(systemName: AppSymbol.xmarkCircle)
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    // 44pt target, glyph-sized footprint so the layout does not move.
                    .padding(.horizontal, -12)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            .glassEffect(.regular.interactive(), in: .capsule)
            filterButton
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var filterButton: some View {
        Button {
            showFilterSheet = true
        } label: {
            Image(systemName: vm.filter.isDefault ? AppSymbol.filter : AppSymbol.filterActive)
                .font(.body.weight(.medium))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel("Filters")
        .accessibilityIdentifier("search.filterButton")
    }

    private func submit() {
        vm.search()
        isSearchFocused = false
        // The focus binding does not reach the field in `.safeAreaBar` (QA-026), so a
        // tapped suggestion or tile would leave the keyboard up over the results.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func search(_ query: String) {
        vm.query = query
        submit()
    }

    // MARK: - Suggestions (while typing)

    private var suggestions: some View {
        List {
            ForEach(vm.filteredHistory.prefix(3)) { entry in
                Button {
                    search(entry.query)
                } label: {
                    Label(entry.query, systemImage: AppSymbol.clock)
                }
            }
            ForEach(vm.suggestions, id: \.self) { suggestion in
                Button {
                    search(suggestion)
                } label: {
                    Label(suggestion, systemImage: AppSymbol.search)
                }
            }
        }
        .listStyle(.plain)
        .tint(.primary)
        .scrollDismissesKeyboard(.immediately)
        .accessibilityIdentifier(AccessibilityID.Search.suggestionsList)
    }

    // MARK: - Browse (idle)

    private struct BrowseCategory: Identifiable {
        let title: String
        let symbol: String
        var id: String { title }
    }

    private static let categories: [BrowseCategory] = [
        .init(title: "Music", symbol: "music.note"),
        .init(title: "Gaming", symbol: "gamecontroller"),
        .init(title: "News", symbol: "newspaper"),
        .init(title: "Sports", symbol: "sportscourt"),
        .init(title: "Movie trailers", symbol: "film"),
        .init(title: "Podcasts", symbol: "mic"),
        .init(title: "Science", symbol: "atom"),
        .init(title: "Cooking", symbol: "fork.knife"),
    ]

    private var browseView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if !vm.history.isEmpty {
                    recentSearches
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("Browse")
                        .font(.headline.weight(.semibold))
                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12
                    ) {
                        ForEach(Self.categories) { category in
                            Button {
                                search(category.title)
                            } label: {
                                VStack(alignment: .leading, spacing: 16) {
                                    Image(systemName: category.symbol)
                                        .font(.title3)
                                        .foregroundStyle(.secondary)
                                        .frame(width: 28, height: 28, alignment: .leading)
                                    Text(category.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                                .background(
                                    Color(.secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("search.browse.\(category.title)")
                        }
                    }
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.immediately)
        .accessibilityIdentifier("search.suggestionsContainer")
    }

    private var recentSearches: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Recent")
                    .font(.headline.weight(.semibold))
                Spacer()
                Button("Clear") { vm.clearHistory() }
                    .font(.subheadline)
                    .accessibilityIdentifier("search.history.clearAll")
            }
            ForEach(vm.history.prefix(6)) { entry in
                HStack(spacing: 12) {
                    Button {
                        search(entry.query)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: AppSymbol.clock)
                                .foregroundStyle(.secondary)
                            Text(entry.query)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("search.history.\(entry.query)")
                    Button {
                        vm.removeHistoryEntry(entry.query)
                    } label: {
                        Image(systemName: AppSymbol.xmark)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // 44pt target, glyph-sized footprint so the rows keep their spacing.
                    .padding(-17)
                    .accessibilityLabel("Remove \(entry.query) from history")
                }
            }
        }
    }

    // MARK: - Active filter chips

    @ViewBuilder
    private var filterChipsRow: some View {
        if !vm.filter.isDefault {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if vm.filter.sortOrder != .relevance {
                        FilterChip(label: LocalizedStringKey(vm.filter.sortOrder.label)) {
                            var f = vm.filter
                            f.sortOrder = .relevance
                            vm.applyFilter(f)
                        }
                    }
                    if vm.filter.uploadDate != .anytime {
                        FilterChip(label: LocalizedStringKey(vm.filter.uploadDate.label)) {
                            var f = vm.filter
                            f.uploadDate = .anytime
                            vm.applyFilter(f)
                        }
                    }
                    if vm.filter.type != .any {
                        FilterChip(label: LocalizedStringKey(vm.filter.type.label)) {
                            var f = vm.filter
                            f.type = .any
                            vm.applyFilter(f)
                        }
                    }
                    if vm.filter.duration != .any {
                        FilterChip(label: LocalizedStringKey(vm.filter.duration.label)) {
                            var f = vm.filter
                            f.duration = .any
                            vm.applyFilter(f)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            }
            Divider()
        }
    }

    // MARK: - Results

    private var resultsView: some View {
        let hideVideoPremieres = store.settings.hideVideoPremieres
        let displayResults = vm.results
            .filter { !hideVideoPremieres || !$0.isUpcoming }
        return List {
            ForEach(displayResults) { video in
                result(video, in: displayResults)
                    .onAppear {
                        if video.id == displayResults.last?.id { vm.loadMore() }
                    }
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 12, leading: 0, bottom: 16, trailing: 0))
            }
            if vm.isLoading {
                // A screen's worth before the first results, one card while paging.
                ForEach(0..<(displayResults.isEmpty ? 3 : 1), id: \.self) { _ in
                    VideoCardSkeleton()
                        .shimmer()
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 12, leading: 0, bottom: 16, trailing: 0))
                }
            } else if vm.error != nil {
                LoadMoreRetryFooter { vm.loadMore() }
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .animation(AppMotion.reveal, value: displayResults.count)
        // The navigation bar is hidden on results, so ask for the fade under the field
        // and status bar ourselves.
        .scrollEdgeEffectStyle(.hard, for: .top)
        .accessibilityIdentifier("search.results")
        .scrollDismissesKeyboard(.immediately)
        .environment(\.hostToast, $toast)
        .toast(message: $toast)
    }

    /// Channels and playlists (Type filter, QA-073) open their page; videos play with the
    /// results as the queue.
    @ViewBuilder private func result(_ video: Video, in results: [Video]) -> some View {
        if video.channelId == video.id {
            NavigationLink(value: ChannelDestination(channelId: video.id)) {
                HStack(spacing: 12) {
                    AvatarImage(url: video.thumbnailURL, name: video.title, size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(video.title)
                            .font(.callout.weight(.medium))
                            .lineLimit(2)
                        if !video.channelTitle.isEmpty {
                            Text(video.channelTitle).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
            .padding(.horizontal, 16)
            .accessibilityIdentifier(AccessibilityID.Search.channelRow)
        } else if video.playlistId == video.id {
            NavigationLink(value: PlaylistDestination(playlistId: video.id, title: video.title)) {
                VideoRowLabel(video: video)
            }
            .padding(.horizontal, 16)
            .accessibilityIdentifier(AccessibilityID.Search.playlistRow)
        } else {
            VideoRow(video: video, style: .card) {
                // Only videos go in the queue.
                let captured = results.filter { $0.channelId != $0.id && $0.playlistId != $0.id }
                Task { @MainActor in
                    await CurrentQueueStore.shared.replaceAll(with: captured)
                    let startIdx = captured.firstIndex(where: { $0.id == video.id }) ?? 0
                    let toPlay = await CurrentQueueStore.shared.videoAt(index: startIdx) ?? video
                    playerRouter.open(video: toPlay, api: api)
                }
            }
        }
    }

}

// MARK: - FilterChip

private struct FilterChip: View {
    let label: LocalizedStringKey
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.caption)
            Button(action: onRemove) {
                Image(systemName: AppSymbol.xmark)
                    .font(.caption2)
            }
            .accessibilityLabel("Remove filter")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(Color(.tertiarySystemFill), in: Capsule())
        .foregroundStyle(.primary)
    }
}

// MARK: - SearchFilterSheet

struct SearchFilterSheet: View {
    let current: SearchFilter
    let onApply: (SearchFilter) -> Void

    @State private var draft: SearchFilter
    @Environment(\.dismiss) private var dismiss

    init(current: SearchFilter, onApply: @escaping (SearchFilter) -> Void) {
        self.current = current
        self.onApply = onApply
        _draft = State(initialValue: current)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Sort by") {
                    Picker("Sort", selection: $draft.sortOrder) {
                        ForEach(SearchFilter.SortOrder.allCases, id: \.self) { order in
                            Text(LocalizedStringKey(order.label)).tag(order)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section("Upload date") {
                    Picker("Upload date", selection: $draft.uploadDate) {
                        ForEach(SearchFilter.UploadDate.allCases, id: \.self) { date in
                            Text(LocalizedStringKey(date.label)).tag(date)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section(String(localized: "search.filter.type", bundle: .module)) {
                    Picker(String(localized: "search.filter.type", bundle: .module), selection: $draft.type) {
                        ForEach(SearchFilter.VideoType.allCases, id: \.self) { type in
                            Text(LocalizedStringKey(type.label)).tag(type)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section("Duration") {
                    Picker("Duration", selection: $draft.duration) {
                        ForEach(SearchFilter.Duration.allCases, id: \.self) { dur in
                            Text(LocalizedStringKey(dur.label)).tag(dur)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                // In the form, not a bottom bar: a floating bar covered the rows (QA-033).
                Section {
                    Button("Reset") { draft = .default }
                        .disabled(draft.isDefault)
                }
            }
            .navigationTitle("Search filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        onApply(draft)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .accessibilityIdentifier("search.filterSheet")
    }
}
