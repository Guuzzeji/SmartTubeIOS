import SmartTubeIOSCore
import SwiftUI

// MARK: - HomeView
//
// YouTube-style home tab.  A horizontal chip bar at the top lets the user
// switch between every available section:
//   • "Home"  chip  → multi-shelf overview (Subscriptions row,
//                      Recommended row) driven by HomeViewModel.
//   • Any other chip → full-screen video feed for that section driven by a
//                      dedicated BrowseViewModel instance.

public struct HomeView: View {
    @State private var homeVM: HomeViewModel
    @State private var sectionVM: BrowseViewModel
    @Environment(AuthService.self) private var auth
    @Environment(SettingsStore.self) private var store
    @Environment(\.innerTubeAPI) private var api
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(PlayerRouter.self) private var playerRouter

    // "Home" is always first; its type is .home.
    @State private var selectedSection: BrowseSection = BrowseSection.allSections[0]
    @State private var selectedVideo: Video?
    @State private var selectedPlaylist: Video?
    @State private var channelDestination: ChannelDestination?
    /// #62: nil = show every subscribed channel's videos. Session-only (not persisted
    /// to AppSettings) — reset when the Subscriptions videoGroups reload from scratch,
    /// same lifetime as a search filter rather than a durable preference.
    @State private var subscriptionsChannelFilter: String? = nil
    @State private var showSignIn = false
    @State private var queueVideosCount: Int = 0
    // Auto-retry tracking: record the video count at the moment a scroll trigger
    // fires so onChange can detect whether the next page helped.
    @State private var needsMore = false
    @State private var countAtTrigger = 0
    private var visibleSections: [BrowseSection] {
        let types = store.settings.enabledSections
        var all: [BrowseSection] =
            types.isEmpty
            ? BrowseSection.defaultSections
            : types.compactMap { type in BrowseSection.allSections.first { $0.type == type } }
        // Always keep a "Recommended" chip directly after the "Home" chip so the
        // user can filter to only recommended videos regardless of settings.
        if !all.contains(where: { $0.type == .recommended }),
            let homeIdx = all.firstIndex(where: { $0.type == .home })
        {
            all.insert(BrowseSection(type: .recommended), at: homeIdx + 1)
        }
        return all
    }

    public init(api: InnerTubeAPI) {
        _homeVM = State(initialValue: HomeViewModel(api: api))
        _sectionVM = State(initialValue: BrowseViewModel(api: api))
    }

    // MARK: - Body

    public var body: some View {
        VStack(spacing: 0) {
            chipBar
            Divider()
            contentArea
                .navigationDestination(item: $selectedPlaylist) { stub in
                    PlaylistView(playlistId: stub.id, playlistTitle: stub.title, api: api)
                }
                .navigationDestination(item: $channelDestination) { dest in
                    ChannelView(channelId: dest.channelId)
                }
        }
        // Player cover is centralised in MainTabView; deep-link handled there too.
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showSignIn) { SignInView() }
        .onReceive(NotificationCenter.default.publisher(for: .openChannel)) { note in
            guard let channelId = note.userInfo?["channelId"] as? String, !channelId.isEmpty else { return }
            channelDestination = ChannelDestination(channelId: channelId)
        }
        .onChange(of: visibleSections) { _, newSections in
            if !newSections.contains(selectedSection), let first = newSections.first {
                selectedSection = first
            }
        }
        .task(id: auth.accessToken) {
            sectionVM.setSettingsProvider(store)
            await homeVM.updateAuthToken(auth.accessToken)
            await sectionVM.updateAuthToken(auth.accessToken)
        }
        .task(id: selectedSection) {
            // Reset auto-retry flags when switching sections to prevent stale
            // triggers from a previous section firing on the new section's content.
            needsMore = false
            // #62: leaving Subscriptions (or a hard refresh landing back on it) drops
            // any channel filter — a stale filter pointing at a channel that no longer
            // has videos in a freshly reloaded feed would otherwise silently show "no
            // videos" with no obvious explanation.
            subscriptionsChannelFilter = nil
            if selectedSection.type == .playlists {
                queueVideosCount = await CurrentQueueStore.shared.videos.count
            } else if selectedSection.type != .home {
                // Safety net: if sectionVM somehow fell out of sync with selectedSection
                // (e.g., the chip action raced with an in-flight cancellation, or an
                // @Observable tracking gap left the view empty), force a reload.
                if sectionVM.currentSection != selectedSection {
                    sectionVM.select(section: selectedSection)
                }
            }
        }
    }

    // MARK: - Chip bar

    private var chipBar: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(visibleSections) { section in
                        chipButton(section: section).id(section.id)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            // Keep the selected chip in view when the section changes by swipe (#159) or
            // App Intent, not by tapping the chip.
            .onChange(of: selectedSection) { _, section in
                withAnimation { proxy.scrollTo(section.id, anchor: .center) }
            }
        }
        .accessibilityIdentifier("home.chipBar")
    }

    private func chipButton(section: BrowseSection) -> some View {
        let isSelected = selectedSection == section
        let action = {
            let isNewSection = selectedSection != section
            if isNewSection {
                select(section)
            } else if section.type != .home, sectionVM.videoGroups.isEmpty && !sectionVM.isLoading {
                // Same chip re-tapped on an empty section — retry the load.
                // This handles failed fetches or cases where an observation gap
                // left the view showing an empty state despite data being available.
                sectionVM.reload(section: section)
            }
        }
        return Button(action: action) {
            Text(section.title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    isSelected ? Color.primary : Color.secondary.opacity(0.15),
                    in: Capsule()
                )
                .foregroundStyle(
                    isSelected
                        ? Color(white: colorScheme == .dark ? 0 : 1)
                        : Color.primary
                )
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.15), value: selectedSection)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func select(_ section: BrowseSection) {
        selectedSection = section
        if section.type != .home { sectionVM.select(section: section) }
    }

    // MARK: - Swipe between sections (#159)

    /// A clearly sideways swipe over the feed moves to the next / previous chip. Attached
    /// only to the vertical feeds, not horizontal rows, whose own scrolling would
    /// otherwise also change the section.
    private var sectionSwipe: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                guard abs(dx) > 80, abs(dx) > abs(dy) * 2 else { return }
                let sections = visibleSections
                guard let index = sections.firstIndex(of: selectedSection) else { return }
                let next = index + (dx < 0 ? 1 : -1)
                guard sections.indices.contains(next) else { return }
                withAnimation(.easeInOut(duration: 0.2)) { select(sections[next]) }
            }
    }

    // MARK: - Content area

    @ViewBuilder
    private var contentArea: some View {
        if selectedSection.type == .home {
            if auth.isSignedIn {
                homeShelves
            } else {
                homeSignedOutPrompt
            }
        } else if selectedSection.type == .channels {
            channelListFeed
                .accessibilityIdentifier("home.sectionContainer")
        } else {
            sectionFeed
                .accessibilityIdentifier("home.sectionContainer")
        }
    }

    @ViewBuilder
    private var channelListFeed: some View {
        if sectionVM.isLoading && sectionVM.subscribedChannels.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if sectionVM.subscribedChannels.isEmpty && !sectionVM.isLoading {
            feedEmptyState
        } else {
            ChannelListView(channels: sectionVM.subscribedChannels) { channel in
                channelDestination = ChannelDestination(channelId: channel.id)
            }
            .simultaneousGesture(sectionSwipe)
        }
    }

    private var homeSignedOutPrompt: some View {
        VStack(spacing: 16) {
            Image(systemName: AppSymbol.personCircleQuestion)
                .font(.system(size: 60))
                .foregroundStyle(.secondary)
            Text("Sign in to see your feed")
                .font(.headline)
                .foregroundStyle(.secondary)
            Button("Sign In") { showSignIn = true }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .simultaneousGesture(sectionSwipe)
    }

    // MARK: - Home shelves  (unified interleaved feed)

    private var homeShelves: some View {
        Group {
            if homeVM.isLoadingAny && homeVM.mergedVideos.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let regularVideos = homeVM.mergedVideos.filter {
                    !store.settings.hideMostRelevantSection || !$0.isMostRelevant
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        VideoGridSection(
                            videos: regularVideos,
                            onSelect: { selectVideo($0, from: regularVideos) },
                            loadMore: { homeVM.loadMoreMerged() }
                        )
                        let isLoadingMore = homeVM.sections.contains { $0.isLoadingMore }
                        if isLoadingMore {
                            ProgressView().frame(maxWidth: .infinity).padding()
                        }
                    }
                }
                .refreshable { homeVM.load() }
                .simultaneousGesture(sectionSwipe)
            }
        }
    }

    // MARK: - Section feed  (non-Home chips)

    @ViewBuilder
    private var sectionFeed: some View {
        if sectionVM.isLoading && sectionVM.videoGroups.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if sectionVM.videoGroups.isEmpty && !sectionVM.isLoading {
            feedEmptyState
        } else {
            feedContent
        }
    }

    private var feedContent: some View {
        let hideMostRelevantSection = selectedSection.type == .subscriptions && store.settings.hideMostRelevantSection
        let hideVideoPremieres = store.settings.hideVideoPremieres
        // #121: History is the one place watched videos are the point — never filtered.
        let applyHideWatched = store.settings.hideWatchedVideos && selectedSection.type != .history
        let hideWatchedThreshold = store.settings.hideWatchedThreshold
        // #62: channel filter only applies to (and is only shown for) Subscriptions —
        // it wouldn't make sense for a single-source list like a specific Channel page,
        // and Home mixes recommendations that don't necessarily come from a subscription.
        let isSubscriptions = selectedSection.type == .subscriptions
        let channelFilter = isSubscriptions ? subscriptionsChannelFilter : nil

        let rowGroups: [VideoGroup] = sectionVM.videoGroups.filter { $0.layout == .row }.map { g in
            var copy = g
            var videos = g.videos
            if hideMostRelevantSection { videos = videos.filter { !$0.isMostRelevant } }
            if hideVideoPremieres { videos = videos.filter { !$0.isUpcoming } }
            if applyHideWatched { videos = videos.filter { !$0.isWatched(threshold: hideWatchedThreshold) } }
            if let channelFilter { videos = videos.filter { $0.channelId == channelFilter } }
            copy.videos = videos
            return copy
        }
        // VStack (not LazyVStack) is required here. LazyVGrid inside LazyVStack
        // collapses to zero height — grid items become invisible and non-tappable
        // because LazyVStack never provides a measured height to LazyVGrid.
        // Row groups are few (typically ≤15 carousels) so eager rendering is fine.
        let gridVideos = sectionVM.videoGroups.filter { $0.layout != .row }
            .flatMap(\.videos)
            .filter { !hideMostRelevantSection || !$0.isMostRelevant }
            .filter { !hideVideoPremieres || !$0.isUpcoming }
            .filter { !applyHideWatched || !$0.isWatched(threshold: hideWatchedThreshold) }
            .filter { channelFilter == nil || $0.channelId == channelFilter }

        // #62: distinct (channelId, channelTitle) pairs across the currently loaded
        // Subscriptions videos, for the channel-filter menu. Derived client-side from
        // whatever's already loaded — no extra network call — so it only ever offers
        // channels with at least one video in the feed right now, not literally every
        // channel the user follows (a channel with zero recent uploads has nothing to
        // filter to anyway).
        let availableChannels: [(id: String, title: String)] = {
            guard isSubscriptions else { return [] }
            var seen = Set<String>()
            var result: [(id: String, title: String)] = []
            for video in sectionVM.videoGroups.flatMap(\.videos) {
                guard let channelId = video.channelId, seen.insert(channelId).inserted else { continue }
                result.append((id: channelId, title: video.channelTitle))
            }
            return result.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }()

        // The raw last video of the last group is the canonical pagination trigger for
        // loadMoreIfNeeded — it checks membership in videoGroups.last, so passing a
        // filtered video won't match if the last group is entirely filtered out.
        let paginationTrigger: Video? = sectionVM.videoGroups.last?.videos.last

        return VStack(spacing: 0) {
            // #62: channel filter, Subscriptions only. Hidden entirely when there's
            // nothing to filter between (0 or 1 distinct channels loaded).
            if isSubscriptions, availableChannels.count > 1 {
                HStack {
                    Menu {
                        Button {
                            subscriptionsChannelFilter = nil
                        } label: {
                            if subscriptionsChannelFilter == nil {
                                Label("All Channels", systemImage: "checkmark")
                            } else {
                                Text("All Channels")
                            }
                        }
                        Divider()
                        ForEach(availableChannels, id: \.id) { channel in
                            Button {
                                subscriptionsChannelFilter = channel.id
                            } label: {
                                if subscriptionsChannelFilter == channel.id {
                                    Label(channel.title, systemImage: "checkmark")
                                } else {
                                    Text(channel.title)
                                }
                            }
                        }
                    } label: {
                        Label(
                            availableChannels.first(where: { $0.id == subscriptionsChannelFilter })?.title
                                ?? "All Channels",
                            systemImage: "line.3.horizontal.decrease.circle"
                        )
                        .font(.subheadline)
                    }
                    .accessibilityIdentifier("home.subscriptionsChannelFilter")
                    Spacer()
                }
                .padding(.horizontal)
                .padding(.vertical, 6)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if selectedSection.type == .playlists, queueVideosCount > 0 {
                        currentQueueRow
                    }
                    ForEach(rowGroups) { group in
                        if let title = group.title, !title.isEmpty {
                            Text(title)
                                .font(.headline)
                                .padding(.horizontal)
                                .padding(.top, 16)
                                .padding(.bottom, 4)
                        }
                        VideoRowSection(videos: group.videos, onSelect: { selectVideo($0, from: group.videos) })
                    }
                    if !gridVideos.isEmpty {
                        VideoGridSection(
                            videos: gridVideos,
                            onSelect: { selectVideo($0, from: gridVideos) },
                            loadMore: {
                                // onChange keeps retrying until the list has grown
                                // (or pages are exhausted), so a page whose videos
                                // are all filtered out does not stall pagination.
                                countAtTrigger = sectionVM.videoGroups.flatMap(\.videos).count
                                needsMore = true
                                if let last = paginationTrigger {
                                    sectionVM.loadMoreIfNeeded(lastVideo: last)
                                }
                            }
                        )
                    }
                    if sectionVM.isLoading {
                        ProgressView().frame(maxWidth: .infinity).padding()
                    }
                }
            }
            .accessibilityIdentifier("home.sectionFeed")
            .refreshable { sectionVM.loadContent(refresh: true) }
            .simultaneousGesture(sectionSwipe)
        }
        .onChange(of: sectionVM.videoGroups.flatMap(\.videos).count) { _, _ in
            // After each page load, check whether the list grew past the count
            // recorded when the scroll trigger fired. loadMoreIfNeeded's own guards
            // (nextPageToken, isLoadingMore) prevent runaway loops.
            guard needsMore, let trigger = sectionVM.videoGroups.last?.videos.last else { return }
            if sectionVM.videoGroups.flatMap(\.videos).count > countAtTrigger
                || sectionVM.videoGroups.last?.nextPageToken == nil
            {
                needsMore = false
            } else {
                sectionVM.loadMoreIfNeeded(lastVideo: trigger)
            }
        }
    }

    @ViewBuilder private var currentQueueRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "list.number")
                .font(.title2)
                .frame(width: 44, height: 44)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text("Current Queue")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundStyle(.primary)
                Text("\(queueVideosCount) video\(queueVideosCount == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture {
            selectedPlaylist = Video(
                id: CurrentQueueStore.playlistID,
                title: "Current Queue",
                channelTitle: ""
            )
        }
        .accessibilityIdentifier("home.currentQueueRow")
        Divider().padding(.horizontal)
    }

    private var feedEmptyState: some View {
        VStack(spacing: 16) {
            if sectionVM.isAuthRequired && !auth.isSignedIn {
                Image(systemName: AppSymbol.personCircleWarning)
                    .font(.system(size: 60))
                    .foregroundStyle(.secondary)
                Text("Sign in to see this section")
                    .font(.title3)
                Text("Your Google account is required.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Sign In") { showSignIn = true }
                    .buttonStyle(.borderedProminent)
            } else if !auth.isSignedIn && (selectedSection.type == .subscriptions || selectedSection.type == .channels)
            {
                Image(systemName: "person.badge.plus")
                    .font(.system(size: 60))
                    .foregroundStyle(.secondary)
                Text("Follow channels to see their latest videos here")
                    .font(.title3)
                    .multilineTextAlignment(.center)
                Text("Search for a channel and tap Follow.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Search") {
                    NotificationCenter.default.post(name: .navigateToSearch, object: nil)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Image(systemName: AppSymbol.tvPlay)
                    .font(.system(size: 60))
                    .foregroundStyle(.secondary)
                Text("Nothing here yet")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Button("Refresh") { sectionVM.loadContent(refresh: true) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .simultaneousGesture(sectionSwipe)
    }

    // MARK: - Video selection

    private func selectVideo(_ video: Video, from groupVideos: [Video]) {
        if video.playlistId == video.id {
            selectedPlaylist = video
        } else {
            playerRouter.open(video: video, api: api)
        }
    }
}
