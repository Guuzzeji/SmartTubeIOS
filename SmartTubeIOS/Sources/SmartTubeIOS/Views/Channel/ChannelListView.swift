import SmartTubeIOSCore
import SwiftUI

// MARK: - ChannelListView
//
// Account > Channels: the account's subscribed channels when signed in, the
// on-device followed channels when signed out (BrowseViewModel `.channels`).

struct ChannelListView: View {
    @State private var vm: BrowseViewModel
    @Environment(AuthService.self) private var auth
    @State private var loadedToken: String?? = .none

    init(api: InnerTubeAPI) {
        _vm = State(initialValue: BrowseViewModel(api: api, initialSection: BrowseSection(type: .channels)))
    }

    var body: some View {
        Group {
            if vm.subscribedChannels.isEmpty {
                if vm.isLoading {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if vm.error != nil {
                    FeedEmptyState(
                        content: .loadFailed("channels"),
                        retry: { vm.loadContent(refresh: true, source: "retry") })
                } else {
                    FeedEmptyState(
                        content: .init(
                            title: "No channels yet", text: "Channels you subscribe to appear here",
                            symbol: AppSymbol.channels),
                        showsSearchShortcut: true)
                }
            } else {
                List(vm.subscribedChannels) { channel in
                    NavigationLink(value: ChannelDestination(channelId: channel.id)) {
                        HStack(spacing: 12) {
                            AvatarImage(url: channel.thumbnailURL)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(channel.title.isEmpty ? "Unknown channel" : channel.title)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                if let count = channel.subscriberCount {
                                    Text(count)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .refreshable { vm.loadContent(refresh: true, keepContent: true, source: "pullToRefresh") }
        .navigationTitle("Channels")
        .task(id: auth.accessToken) {
            guard loadedToken != .some(auth.accessToken) else { return }
            loadedToken = .some(auth.accessToken)
            await vm.updateAuthToken(auth.accessToken)
            if auth.accessToken == nil { vm.loadContent(refresh: true, source: "signedOut") }
        }
        // Subscribe/unsubscribe elsewhere (watch page, channel page) changes the account's list.
        .onChange(of: vm.subscribedChannels) { _, channels in
            if auth.isSignedIn { AccountSubscriptionStore.shared.seedIfNeeded(channels) }
        }
        .onChange(of: AccountSubscriptionStore.shared.channelIds) { old, new in
            if auth.isSignedIn, old != nil, new != nil { vm.loadContent(refresh: true, source: "subscriptionChanged") }
        }
    }
}
