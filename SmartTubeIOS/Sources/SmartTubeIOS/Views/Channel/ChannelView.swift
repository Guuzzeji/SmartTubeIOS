import SmartTubeIOSCore
import SwiftUI

// MARK: - ChannelView
//
// A channel page like the YouTube app's: banner, avatar, name, handle, counts,
// description and Subscribe, then a pinned Videos | Playlists switch.

public struct ChannelView: View {
    public let channelId: String
    @State private var vm = ChannelViewModel()
    @State private var tab: Tab = .videos
    @State private var showDescription = false
    /// The scroll view's top inset (status bar + navigation bar); the hero banner
    /// extends up by this much so it runs behind them.
    @State private var topInset: CGFloat = 0
    @Environment(SettingsStore.self) private var store

    enum Tab: String, CaseIterable {
        case videos = "Videos"
        case playlists = "Playlists"
    }

    public init(channelId: String) {
        self.channelId = channelId
    }

    public var body: some View {
        Group {
            if vm.isLoading && vm.channel == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("channel.view")
            } else {
                content
            }
        }
        .navigationTitle(vm.channel?.title ?? "Channel")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if vm.channel == nil { vm.load(channelId: channelId) } }
        .alert("Can't load channel", isPresented: .constant(vm.error != nil), presenting: vm.error) { _ in
            Button("Retry") { vm.load(channelId: channelId) }
            Button("Dismiss", role: .cancel) { vm.error = nil }
        } message: { err in
            Text(err.localizedDescription)
        }
        .toolbar {
            // The name shows large under the avatar; keep the bar clear over the banner.
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
            if let channel = vm.channel {
                ToolbarItem(placement: .topBarTrailing) {
                    let isExcluded = store.settings.sponsorBlockExcludedChannels[channel.id] != nil
                    Menu {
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
                    }
                    .accessibilityLabel("More")
                    .accessibilityIdentifier("channel.sponsorBlockButton")
                }
            }
        }
        .sheet(isPresented: $showDescription) {
            if let channel = vm.channel { ChannelAboutSheet(channel: channel) }
        }
    }

    private var content: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                if let channel = vm.channel {
                    header(channel)
                }
                Section {
                    switch tab {
                    case .videos: videosList
                    case .playlists: playlistsList
                    }
                } header: {
                    Picker("Section", selection: $tab) {
                        ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color(.systemBackground))
                    .accessibilityIdentifier("channel.tabPicker")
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
        .refreshable { vm.load(channelId: channelId) }
        .accessibilityIdentifier("channel.view")
    }

    // MARK: - Header

    private func header(_ channel: Channel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            heroBanner(channel)
            VStack(alignment: .leading, spacing: 16) {
                // The avatar overlaps the banner's bottom edge.
                AvatarImage(url: channel.thumbnailURL, name: channel.title, size: 88)
                    .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 4))
                    .padding(.top, -44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(channel.title)
                        .font(.title.weight(.bold))
                        .lineLimit(2)
                        .accessibilityIdentifier("channel.title")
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
                    channelId: channel.id, title: channel.title, thumbnailURL: channel.thumbnailURL, isWide: true)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .accessibilityIdentifier("channel.header")
    }

    /// Hero from the very top of the screen, behind the status and navigation bars.
    /// The whole banner shows, centered and edge to edge below the bars; a blurred,
    /// zoomed copy fills the rest (banners are about 6:1, too wide to fill the hero).
    /// Without a banner, the avatar blurred stands in.
    private func heroBanner(_ channel: Channel) -> some View {
        let visibleHeight: CGFloat = 150
        let url = channel.bannerURL ?? channel.thumbnailURL
        return Color.clear
            .overlay {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill().blur(radius: 30).scaleEffect(1.4)
                } placeholder: {
                    Color(.secondarySystemFill)
                }
                // The frosted backdrop dissolves into the page instead of ending on a line.
                .mask {
                    LinearGradient(
                        stops: [.init(color: .black, location: 0.55), .init(color: .clear, location: 1)],
                        startPoint: .top, endPoint: .bottom)
                }
            }
            .overlay(alignment: .top) {
                if let banner = channel.bannerURL {
                    AsyncImage(url: banner) {
                        $0.resizable().scaledToFit()
                            // Soft top and bottom edges so it melts into the frosted backdrop.
                            .mask {
                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0), .init(color: .black, location: 0.2),
                                        .init(color: .black, location: 0.7), .init(color: .clear, location: 1),
                                    ],
                                    startPoint: .top, endPoint: .bottom)
                            }
                    } placeholder: {
                        Color.clear
                    }
                    .frame(maxWidth: .infinity, maxHeight: visibleHeight)
                    .frame(height: visibleHeight)
                    .padding(.top, topInset)
                }
            }
            // A neutral scrim keeps the status bar and back button legible on light banners.
            .overlay(alignment: .top) {
                LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: topInset)
            }
            .frame(height: visibleHeight + topInset)
            .clipped()
            .padding(.top, -topInset)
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
        LazyVStack(spacing: 28) {
            ForEach(vm.videos) { video in
                VideoRow(video: video, style: .card, showsChannel: false)
                    .onAppear { if video.id == vm.videos.last?.id { vm.loadMore() } }
            }
            if vm.isLoading {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 8)
    }

    // MARK: - Playlists

    @ViewBuilder private var playlistsList: some View {
        Group {
            if let playlists = vm.playlists {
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
                ProgressView().frame(maxWidth: .infinity).padding(.top, 32)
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
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(.tertiarySystemFill))
                    .padding(.horizontal, 12)
                    .offset(y: -6)
                RoundedRectangle(cornerRadius: 6, style: .continuous)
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
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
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
            .frame(width: 160, height: 90)
            .padding(.top, 6)
            VStack(alignment: .leading, spacing: 4) {
                Text(playlist.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(playlist.videoCount.map { "Playlist · \($0) videos" } ?? "Playlist")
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

/// Follows a channel on this device (LocalSubscriptionStore). Signed in, the feed comes
/// from the account's own subscriptions, which the app can't change yet, so the button
/// is hidden there.
struct SubscribeButton: View {
    let channelId: String
    let title: String
    var thumbnailURL: URL? = nil
    /// Full width, large (channel page header).
    var isWide = false

    @Environment(AuthService.self) private var auth
    @State private var isSubscribed = false

    var body: some View {
        if !auth.isSignedIn {
            Group {
                if isSubscribed {
                    Button {
                        Task { await toggle() }
                    } label: {
                        label("Subscribed")
                    }
                    .buttonStyle(.bordered)
                    .tint(.secondary)
                } else {
                    Button {
                        Task { await toggle() }
                    } label: {
                        label("Subscribe")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                }
            }
            .controlSize(isWide ? .large : .regular)
            .font(.subheadline.weight(.medium))
            .buttonBorderShape(.capsule)
            .accessibilityIdentifier("channel.followButton")
            .task(id: channelId) { isSubscribed = await LocalSubscriptionStore.shared.isFollowing(channelId) }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).frame(maxWidth: isWide ? .infinity : nil)
    }

    private func toggle() async {
        if isSubscribed {
            await LocalSubscriptionStore.shared.unfollow(channelId: channelId)
        } else {
            await LocalSubscriptionStore.shared.follow(
                LocalChannel(id: channelId, title: title, thumbnailURL: thumbnailURL))
        }
        isSubscribed.toggle()
    }
}
