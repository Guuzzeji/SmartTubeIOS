import SmartTubeIOSCore
import SwiftUI
import os

// MARK: - ChannelView
//
// A channel page like the YouTube app's: banner, avatar, name, handle, counts,
// description and Subscribe, then a pinned Videos | Playlists switch.

public struct ChannelView: View {
    public let channelId: String
    @State private var vm: ChannelViewModel
    @State private var tab: Tab = .videos
    @State private var showDescription = false
    /// The scroll view's top inset (status bar + navigation bar); the hero banner
    /// extends up by this much so it runs behind them.
    @State private var topInset: CGFloat = 0
    /// How far the page is pulled down past the top; the banner grows by this much.
    @State private var overscroll: CGFloat = 0
    @State private var isPickerScrolledAway = false
    @Environment(SettingsStore.self) private var store

    enum Tab: String, CaseIterable {
        case videos = "Videos"
        case playlists = "Playlists"
    }

    public init(channelId: String, api: InnerTubeAPI) {
        self.channelId = channelId
        _vm = State(initialValue: ChannelViewModel(api: api))
    }

    public var body: some View {
        // A real container, not Group, so the swap below animates as one.
        ZStack {
            if vm.isLoading && vm.channel == nil {
                VideoFeedSkeleton()
                    .accessibilityIdentifier("channel.view")
            } else if vm.channel == nil && vm.error != nil {
                FeedEmptyState(content: .loadFailed("channel"), retry: { vm.load(channelId: channelId) })
            } else {
                content.transition(.blurReplace)
            }
        }
        .animation(AppMotion.reveal, value: vm.isLoading && vm.channel == nil)
        .navigationTitle(vm.channel?.title ?? "Channel")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if vm.channel == nil { vm.load(channelId: channelId) } }
        // Paging failures only; a failed first load is the empty state above.
        .alert("Can't load channel", isPresented: .constant(vm.channel != nil && vm.error != nil), presenting: vm.error)
        { _ in
            Button("Retry") { vm.load(channelId: channelId) }
            Button("Dismiss", role: .cancel) { vm.error = nil }
        } message: { err in
            Text(err.localizedDescription)
        }
        .toolbar {
            // The name shows large under the avatar; keep the bar clear over the banner.
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
        }
        .sheet(isPresented: $showDescription) {
            if let channel = vm.channel { ChannelAboutSheet(channel: channel) }
        }
    }

    private var content: some View {
        ScrollViewReader { proxy in
            scrollContent
                .overlay(alignment: .bottomTrailing) {
                    if isPickerScrolledAway {
                        floatingTabButtons { item in
                            // Scroll to the switch first, then swap the list: swapping a long
                            // list for a short one while far down left the page past the end
                            // of the new content (a blank screen).
                            proxy.scrollTo(Self.pickerID, anchor: .top)
                            tab = item
                        }
                    }
                }
        }
    }

    private static let pickerID = "channel.tabPicker"

    private var scrollContent: some View {
        ScrollView {
            // Not lazy: the header and switch must always exist so the floating buttons can
            // scroll back to the switch. The lists inside are lazy.
            VStack(alignment: .leading, spacing: 0) {
                if let channel = vm.channel {
                    header(channel)
                }
                Picker("Section", selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .accessibilityIdentifier("channel.tabPicker")
                .id(Self.pickerID)
                // Once the switch scrolls under the navigation bar, floating buttons take over.
                .onGeometryChange(for: Bool.self) {
                    $0.frame(in: .scrollView).maxY < 0
                } action: { gone in
                    withAnimation(AppMotion.standard) { isPickerScrolledAway = gone }
                }
                switch tab {
                case .videos: videosList
                case .playlists: playlistsList
                }
            }
            .padding(.bottom, 24)
        }
        // Stay at the top while the header and then the videos load in above the fold.
        .defaultScrollAnchor(.top, for: .sizeChanges)
        .onScrollGeometryChange(for: CGFloat.self) {
            $0.contentInsets.top
        } action: { _, inset in
            topInset = inset
        }
        .onScrollGeometryChange(for: CGFloat.self) {
            max(-($0.contentOffset.y + $0.contentInsets.top), 0)
        } action: { _, pulled in
            overscroll = pulled
        }
        .refreshable { vm.load(channelId: channelId) }
        .accessibilityIdentifier("channel.view")
    }

    /// Videos and Playlists as glass buttons stacked on the right, above the search button.
    private func floatingTabButtons(select: @escaping (Tab) -> Void) -> some View {
        GlassEffectContainer(spacing: 8) {
            VStack(spacing: 8) {
                ForEach(Tab.allCases, id: \.self) { item in
                    Button {
                        select(item)
                    } label: {
                        Image(systemName: item == .videos ? AppSymbol.playRectangle : AppSymbol.playlists)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(tab == item ? Color.white : Color.primary)
                            .frame(width: 48, height: 48)
                            // The whole circle takes the tap, not just the glyph; otherwise
                            // taps fell through to the video card underneath.
                            .contentShape(Circle())
                            .glassEffect(
                                tab == item ? .regular.tint(.red).interactive() : .regular.interactive(), in: .circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.rawValue)
                    .accessibilityAddTraits(tab == item ? .isSelected : [])
                }
            }
        }
        // These only show after scrolling down, when the tab bar has minimized: same size
        // as its search button then (48pt), centered over it (52pt from the trailing edge).
        .padding(.trailing, 28)
        .padding(.bottom, 8)
        .transition(.scale(scale: 0.8, anchor: .bottomTrailing).combined(with: .opacity))
        .accessibilityIdentifier("channel.floatingTabs")
    }

    private func moreMenu(_ channel: Channel) -> some View {
        let isExcluded = store.settings.sponsorBlockExcludedChannels[channel.id] != nil
        return Menu {
            Button(isExcluded ? "Use SponsorBlock on this channel" : "Exclude from SponsorBlock") {
                if isExcluded {
                    store.settings.sponsorBlockExcludedChannels.removeValue(forKey: channel.id)
                } else {
                    store.settings.sponsorBlockExcludedChannels[channel.id] = channel.title
                }
            }
            if let url = URL(string: "https://www.youtube.com/channel/\(channel.id)") {
                ShareLink(item: url) { Label("Share", systemImage: AppSymbol.share) }
            }
        } label: {
            Image(systemName: AppSymbol.more)
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .tint(.primary)
        .accessibilityLabel("More")
        .accessibilityIdentifier(AccessibilityID.Channel.sponsorBlockButton)
    }

    // MARK: - Header

    private func header(_ channel: Channel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            heroBanner(channel)
            VStack(alignment: .leading, spacing: 16) {
                // The avatar overlaps the banner's bottom edge.
                HStack(alignment: .top) {
                    AvatarImage(url: channel.thumbnailURL, name: channel.title, size: 88)
                        .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 4))
                    Spacer(minLength: 0)
                    // In the white space beside the avatar: 16pt below the banner (the
                    // avatar's top half overlaps the banner by 44pt), matching the 16pt
                    // side margin.
                    moreMenu(channel)
                        .padding(.top, 44 + 16)
                }
                .padding(.top, -44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(channel.title)
                        .font(.title.weight(.bold))
                        .lineLimit(2)
                        .accessibilityIdentifier(AccessibilityID.Channel.title)
                    let details = [channel.handle, channel.subscriberCount, channel.videoCount].compactMap { $0 }
                    if !details.isEmpty {
                        Text(details.joined(separator: " · "))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                if let description = channel.description, !description.isEmpty {
                    Button {
                        showDescription = true
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(description)
                                .lineLimit(2)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                            Image(systemName: AppSymbol.chevronRight)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .font(.subheadline)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows the channel description")
                }
                SubscribeButton(
                    channelId: channel.id, title: channel.title, thumbnailURL: channel.thumbnailURL,
                    handle: channel.handle, videoId: vm.videos.first?.id,
                    waitsForVideo: vm.isLoading && vm.videos.isEmpty,
                    isWide: true)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        // A container element: otherwise the header's id overrides every control's own (QA-032).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Channel.header)
    }

    /// Full-bleed hero from the very top of the screen, behind the status and navigation
    /// bars: the banner stretched to fill, centered on the screen. Without a banner, the
    /// avatar blurred stands in.
    private func heroBanner(_ channel: Channel) -> some View {
        let visibleHeight: CGFloat = 120
        return Color(.secondarySystemFill)
            .overlay {
                GeometryReader { geo in
                    Group {
                        if let banner = channel.bannerURL {
                            AsyncImage(url: banner) {
                                $0.resizable().scaledToFill()
                            } placeholder: {
                                Color.clear
                            }
                        } else {
                            AsyncImage(url: channel.thumbnailURL) {
                                $0.resizable().scaledToFill().blur(radius: 40)
                            } placeholder: {
                                Color.clear
                            }
                        }
                    }
                    // Fill the hero and crop evenly on both sides.
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
                    .clipped()
                }
            }
            // A neutral scrim keeps the status bar and back button legible on light banners.
            .overlay(alignment: .top) {
                LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: topInset)
            }
            // Pulling down stretches the banner up into the gap instead of showing white.
            .frame(height: visibleHeight + topInset + overscroll)
            .clipped()
            .padding(.top, -topInset - overscroll)
            .accessibilityHidden(true)
    }

    // MARK: - Videos

    @ViewBuilder private var videosList: some View {
        if !vm.isLoading && vm.videos.isEmpty {
            Text("No videos yet")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 32)
        }
        LazyVStack(spacing: 32) {
            ForEach(vm.videos) { video in
                VideoRow(video: video, style: .card, showsChannel: false)
                    .onAppear { if video.id == vm.videos.last?.id { vm.loadMore() } }
            }
            if vm.isLoading {
                // A screen's worth before the first page, one card while paging.
                VStack(spacing: 32) {
                    ForEach(0..<(vm.videos.isEmpty ? 3 : 1), id: \.self) { _ in VideoCardSkeleton() }
                }
                .shimmer()
                .transition(.blurReplace)
            }
        }
        .animation(AppMotion.reveal, value: vm.videos.count)
        .padding(.top, 8)
    }

    // MARK: - Playlists

    @ViewBuilder private var playlistsList: some View {
        Group {
            if vm.playlistsError != nil {
                // Inside the page's scroll view, so give the (scrolling) empty state a height.
                FeedEmptyState(content: .loadFailed("playlists"), retry: { Task { await vm.loadPlaylists() } })
                    .frame(height: 320)
            } else if let playlists = vm.playlists {
                if playlists.isEmpty {
                    Text("No playlists")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 32)
                } else {
                    LazyVStack(spacing: 16) {
                        ForEach(playlists) { playlist in
                            NavigationLink(value: PlaylistDestination(playlistId: playlist.id, title: playlist.title)) {
                                ChannelPlaylistRow(playlist: playlist)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }
            } else {
                VStack(spacing: 32) {
                    ForEach(0..<3, id: \.self) { _ in VideoCardSkeleton() }
                }
                .shimmer()
                .padding(.top, 8)
            }
        }
        .task { await vm.loadPlaylists() }
    }
}

// MARK: - ChannelPlaylistRow

/// A playlist as a stacked thumbnail with its video count, title and "Playlist".
private struct ChannelPlaylistRow: View {
    let playlist: PlaylistInfo

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack(alignment: .top) {
                // Two plates behind the thumbnail read as a stack of videos.
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(.tertiarySystemFill))
                    .padding(.horizontal, 12)
                    .offset(y: -6)
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(.secondarySystemFill))
                    .padding(.horizontal, 6)
                    .offset(y: -3)
                Color(.secondarySystemFill)
                    .overlay {
                        AsyncImage(url: playlist.thumbnailURL) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Color.clear
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: VideoThumbnail.rowCornerRadius, style: .continuous))
                    .overlay(alignment: .bottomTrailing) {
                        if let count = playlist.videoCount {
                            Label("\(count)", systemImage: AppSymbol.playlists)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 4))
                                .padding(6)
                        }
                    }
            }
            // Same width as VideoRowLabel's thumbnail.
            .frame(width: VideoRowLabel.thumbnailWidth, height: VideoRowLabel.thumbnailWidth * 9 / 16)
            .padding(.top, 6)
            VStack(alignment: .leading, spacing: 4) {
                Text(playlist.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(playlist.videoCount.map { "Playlist · \(Video.countText($0))" } ?? "Playlist")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 6)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - ChannelAboutSheet

private struct ChannelAboutSheet: View {
    let channel: Channel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let description = channel.description {
                        Text(descriptionAttributedString(description))
                            .font(.subheadline)
                            .textSelection(.enabled)
                    }
                    let details = [channel.handle, channel.subscriberCount, channel.videoCount].compactMap { $0 }
                    if !details.isEmpty {
                        Text(details.joined(separator: " · "))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(channel.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - SubscribeButton

/// Signed out, follows a channel on this device (LocalSubscriptionStore). Signed in,
/// subscribes the account on YouTube; the state comes from AccountSubscriptionStore,
/// read per channel from the subscribe button on `videoId` when there is one. The watch
/// page passes no `videoId`: its view model marks the store from the video's own `/next`.
struct SubscribeButton: View {
    let channelId: String
    let title: String
    var thumbnailURL: URL? = nil
    var handle: String? = nil
    /// One of the channel's videos; its `/next` response carries the account's real state.
    var videoId: String? = nil
    /// The caller is still loading `videoId`: keep the spinner rather than show the list's guess.
    var waitsForVideo = false
    /// Full width, large (channel page header).
    var isWide = false

    @Environment(AuthService.self) private var auth
    @Environment(\.innerTubeAPI) private var api
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var account = AccountSubscriptionStore.shared
    @State private var isFollowing = false
    @State private var isBusy = false
    @State private var isLoading = false
    @State private var failure: String?
    /// Bumped only by taps, so loading the saved state doesn't fire a haptic.
    @State private var taps = 0
    @Namespace private var glass

    private var isSubscribed: Bool { auth.isSignedIn ? account.contains(channelId, handle: handle) : isFollowing }

    /// Red glass "Subscribe" melts into clear glass "Subscribed". Unsubscribing goes through
    /// a menu so a stray tap on "Subscribed" can't undo it.
    var body: some View {
        GlassEffectContainer {
            Group {
                if isSubscribed {
                    Menu {
                        Button("Unsubscribe", role: .destructive) { Task { await toggle() } }
                    } label: {
                        pill
                    }
                } else {
                    Button {
                        Task { await toggle() }
                    } label: {
                        pill
                    }
                    .buttonStyle(.plain)
                }
            }
            .accessibilityIdentifier(AccessibilityID.Channel.followButton)
        }
        .disabled(isLoading || isBusy)
        .sensoryFeedback(trigger: taps) { _, _ in isSubscribed ? .success : .impact(weight: .light) }
        .alert(
            "Can't update subscription", isPresented: Binding(get: { failure != nil }, set: { _ in failure = nil })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
        .task(id: "\(channelId)|\(videoId ?? "")|\(waitsForVideo)|\(auth.activeAccountID ?? "")|\(auth.isSignedIn)") {
            if auth.isSignedIn {
                // A spinner only until there's a first answer; a failed load leaves
                // "Subscribe" usable (subscribing twice is harmless). The list names only
                // channels with recent videos, so its "no" waits for the channel's own
                // button when one is coming (QA-025).
                let buttonComing = waitsForVideo || videoId != nil
                isLoading = !account.isKnown(channelId) || (buttonComing && !isSubscribed)
                guard !waitsForVideo else { return }
                defer { isLoading = false }
                let tapsBefore = taps
                if let videoId, let state = try? await api.fetchIsSubscribed(channelId: channelId, videoId: videoId) {
                    // A tap while this was in flight wins over the older answer (QA-095).
                    guard !Task.isCancelled, taps == tapsBefore, !isBusy else { return }
                    account.mark(channelId, subscribed: state)
                } else {
                    await account.loadIfNeeded { [api] in try await api.fetchSubscribedChannels() }
                }
            } else {
                isFollowing = await LocalSubscriptionStore.shared.isFollowing(channelId)
            }
        }
    }

    private var pill: some View {
        Label(
            isSubscribed ? "Subscribed" : "Subscribe",
            systemImage: isSubscribed ? AppSymbol.checkmark : AppSymbol.plus
        )
        .contentTransition(.symbolEffect(.replace))
        .opacity(isLoading || isBusy ? 0 : 1)
        .overlay { if isLoading || isBusy { ProgressView().tint(isSubscribed ? nil : .white) } }
        .font((isWide ? Font.body : .subheadline).weight(.semibold))
        .foregroundStyle(isSubscribed ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
        .padding(.horizontal, isWide ? 20 : 14)
        .padding(.vertical, isWide ? 12 : 8)
        .frame(maxWidth: isWide ? .infinity : nil)
        .contentShape(.capsule)
        .glassEffect(isSubscribed ? .regular.interactive() : .regular.tint(.red).interactive(), in: .capsule)
        .glassEffectID("subscribe", in: glass)
    }

    private func toggle() async {
        let subscribe = !isSubscribed
        if auth.isSignedIn {
            isBusy = true
            defer { isBusy = false }
            do {
                if subscribe {
                    try await api.subscribe(channelId: channelId)
                } else {
                    try await api.unsubscribe(channelId: channelId)
                }
            } catch {
                subscribeLog.error("subscribe=\(subscribe) failed: \(error.localizedDescription, privacy: .public)")
                failure = error.localizedDescription
                return
            }
            withAnimation(reduceMotion ? .default : .bouncy) { account.mark(channelId, subscribed: subscribe) }
        } else {
            if subscribe {
                await LocalSubscriptionStore.shared.follow(
                    LocalChannel(id: channelId, title: title, thumbnailURL: thumbnailURL))
            } else {
                await LocalSubscriptionStore.shared.unfollow(channelId: channelId)
            }
            withAnimation(reduceMotion ? .default : .bouncy) { isFollowing = subscribe }
        }
        taps += 1
    }
}

private let subscribeLog = Logger(subsystem: appSubsystem, category: "Subscribe")
