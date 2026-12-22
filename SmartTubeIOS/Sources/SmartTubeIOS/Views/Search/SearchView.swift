import SmartTubeIOSCore
import SwiftUI

// MARK: - SearchView
//
// The search tab. Uses the system search field (`.searchable`), which iOS 26 places
// at the bottom next to the tab bar. Idle: recent searches and a browse grid. Typing:
// recent matches and live suggestions as search completions. Submitted: results.

public struct SearchView: View {
    @Environment(SearchViewModel.self) private var vm
    @Environment(\.innerTubeAPI) private var api
    @Environment(SettingsStore.self) private var store
    @State private var showFilterSheet = false
    @State private var hasSubmitted = false
    @FocusState private var isSearchFocused: Bool
    @Environment(PlayerRouter.self) private var playerRouter

    public init() {}

    public var body: some View {
        @Bindable var vm = vm
        Group {
            if vm.isLoading || !vm.results.isEmpty {
                VStack(spacing: 0) {
                    filterChipsRow
                    resultsView
                }
            } else if hasSubmitted, !vm.query.isEmpty {
                ContentUnavailableView.search(text: vm.query)
            } else {
                browseView
            }
        }
        .navigationTitle("Search")
        .searchable(text: $vm.query, prompt: "Search YouTube")
        .searchFocused($isSearchFocused)
        .searchSuggestions { suggestions }
        .onSubmit(of: .search) { submit() }
        .onChange(of: vm.query) { _, query in
            if query.isEmpty { hasSubmitted = false }
        }
        .toolbar {
            if hasSubmitted || !vm.filter.isDefault {
                ToolbarItem(placement: .topBarTrailing) {
                    filterButton
                }
            }
        }
        .sheet(isPresented: $showFilterSheet) {
            SearchFilterSheet(current: vm.filter) { newFilter in
                vm.applyFilter(newFilter)
            }
        }
        .task(id: vm.query) { await vm.updateSuggestions(for: vm.query) }
    }

    private var filterButton: some View {
        Button {
            showFilterSheet = true
        } label: {
            Image(systemName: vm.filter.isDefault ? AppSymbol.filter : AppSymbol.filterActive)
        }
        .accessibilityLabel("Filters")
        .accessibilityIdentifier("search.filterButton")
    }

    private func submit() {
        vm.search()
        hasSubmitted = true
        isSearchFocused = false
    }

    private func search(_ query: String) {
        vm.query = query
        submit()
    }

    // MARK: - Suggestions (while typing)

    @ViewBuilder private var suggestions: some View {
        if !vm.query.isEmpty {
            ForEach(vm.filteredHistory.prefix(3)) { entry in
                Label(entry.query, systemImage: AppSymbol.clock)
                    .searchCompletion(entry.query)
            }
            ForEach(vm.suggestions, id: \.self) { suggestion in
                Label(suggestion, systemImage: AppSymbol.search)
                    .searchCompletion(suggestion)
            }
        }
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
                    }
                    .buttonStyle(.plain)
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
                VideoRow(video: video, style: .card) {
                    let captured = displayResults
                    Task { @MainActor in
                        await CurrentQueueStore.shared.replaceAll(with: captured)
                        let startIdx = captured.firstIndex(where: { $0.id == video.id }) ?? 0
                        let toPlay = await CurrentQueueStore.shared.videoAt(index: startIdx) ?? video
                        playerRouter.open(video: toPlay, api: api)
                    }
                }
                .onAppear {
                    if video.id == displayResults.last?.id { vm.loadMore() }
                }
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 16, trailing: 16))
            }
            if vm.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .accessibilityIdentifier("search.results")
        .scrollDismissesKeyboard(.immediately)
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
                ToolbarItem(placement: .bottomBar) {
                    Button("Reset") { draft = .default }
                        .disabled(draft.isDefault)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .accessibilityIdentifier("search.filterSheet")
    }
}
