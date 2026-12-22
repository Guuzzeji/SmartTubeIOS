import SmartTubeIOSCore
import SwiftUI

// MARK: - ChannelView
//
// A channel's header and its uploads as one list of VideoRows.

public struct ChannelView: View {
    public let channelId: String
    @State private var vm = ChannelViewModel()
    @Environment(SettingsStore.self) private var store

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
                    } label: {
                        Image(systemName: AppSymbol.more)
                    }
                    .accessibilityLabel("More")
                    .accessibilityIdentifier("channel.sponsorBlockButton")
                }
            }
        }
    }

    private var content: some View {
        List {
            if let channel = vm.channel {
                header(channel)
                    .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
            }
            if !vm.isLoading && vm.videos.isEmpty {
                Text("No videos yet")
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }
            ForEach(vm.videos) { video in
                VideoRow(video: video, style: .card)
                    .onAppear { if video.id == vm.videos.last?.id { vm.loadMore() } }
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
        .refreshable { vm.load(channelId: channelId) }
        .accessibilityIdentifier("channel.view")
    }

    private func header(_ channel: Channel) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: channel.thumbnailURL) { img in
                img.resizable().scaledToFill()
            } placeholder: {
                Circle().fill(Color(.tertiarySystemFill))
            }
            .frame(width: 56, height: 56)
            .clipShape(Circle())
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(channel.title)
                    .font(.headline)
                    .accessibilityIdentifier("channel.title")
                if let subs = channel.subscriberCount {
                    Text(subs)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            SubscribeButton(channelId: channel.id, title: channel.title, thumbnailURL: channel.thumbnailURL)
        }
        .accessibilityIdentifier("channel.header")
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

    @Environment(AuthService.self) private var auth
    @State private var isSubscribed = false

    var body: some View {
        if !auth.isSignedIn {
            Group {
                if isSubscribed {
                    Button("Subscribed") { Task { await toggle() } }
                        .buttonStyle(.bordered)
                        .tint(.secondary)
                } else {
                    Button("Subscribe") { Task { await toggle() } }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                }
            }
            .font(.subheadline.weight(.medium))
            .buttonBorderShape(.capsule)
            .accessibilityIdentifier("channel.followButton")
            .task(id: channelId) { isSubscribed = await LocalSubscriptionStore.shared.isFollowing(channelId) }
        }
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
