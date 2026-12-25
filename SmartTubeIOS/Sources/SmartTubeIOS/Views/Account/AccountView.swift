import SmartTubeIOSCore
import SwiftUI

// MARK: - AccountView
//
// The 2011 app's "More" tab. Signed out: a quiet Sign in row plus the on-device
// lists. Signed in: an account header (tap to switch accounts or channels) and the
// account's libraries. Settings lives behind the toolbar gear.

struct AccountView: View {
    @Environment(AuthService.self) private var auth
    @Environment(\.innerTubeAPI) private var api
    @State private var showSignIn = false
    @State private var showAccounts = false

    enum Destination: Hashable {
        case history, watchLater, playlists, favorites, channels, settings
    }

    var body: some View {
        List {
            Section {
                if auth.isSignedIn {
                    header
                } else {
                    signedOutHeader
                }
            }
            Section {
                link("History", AppSymbol.history, .history, AccessibilityID.Account.history)
                if auth.isSignedIn {
                    link("Watch later", AppSymbol.watchLater, .watchLater, AccessibilityID.Account.watchLater)
                    NavigationLink(value: PlaylistDestination(playlistId: "LL", title: "Liked videos")) {
                        Label("Liked videos", systemImage: AppSymbol.thumbsUp)
                    }
                    .accessibilityIdentifier(AccessibilityID.Account.liked)
                    link("Playlists", AppSymbol.playlists, .playlists, AccessibilityID.Account.playlists)
                }
                link("Favorites", AppSymbol.favorite, .favorites, AccessibilityID.Account.favorites)
                link("Channels", AppSymbol.channels, .channels, AccessibilityID.Account.channels)
            }
        }
        .tint(.primary)
        .accessibilityIdentifier(AccessibilityID.Account.list)
        .navigationTitle("Account")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: Destination.settings) {
                    Image(systemName: AppSymbol.settings)
                }
                .accessibilityLabel("Settings")
                .accessibilityIdentifier(AccessibilityID.Account.settingsButton)
            }
        }
        .navigationDestination(for: Destination.self) { destination(for: $0) }
        .sheet(isPresented: $showSignIn) { SignInView() }
        .sheet(isPresented: $showAccounts) {
            NavigationStack {
                AccountSwitcherView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showAccounts = false }
                        }
                    }
            }
        }
    }

    private var signedOutHeader: some View {
        VStack(spacing: 12) {
            AvatarImage(url: nil, size: 64)
            VStack(spacing: 4) {
                Text("Sign in to YouTube")
                    .font(.headline.weight(.semibold))
                Text(
                    "Sync your subscriptions, playlists and Watch later. Favorites and history work without an account."
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            }
            Button {
                showSignIn = true
            } label: {
                Text("Sign in")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(.primary)
            .foregroundStyle(Color(.systemBackground))
            .accessibilityIdentifier(AccessibilityID.Account.signIn)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private var header: some View {
        Button {
            showAccounts = true
        } label: {
            HStack(spacing: 16) {
                AvatarImage(url: auth.accountAvatarURL, name: auth.accountName, size: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text(auth.accountName ?? "Google account")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)
                    let channel = auth.activeChannel?.name
                    Text(channel.flatMap { $0 != auth.accountName ? $0 : nil } ?? auth.accountEmail ?? "Switch account")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: AppSymbol.chevronRight)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Switch account or channel")
        .accessibilityIdentifier(AccessibilityID.Account.header)
    }

    private func link(_ title: String, _ symbol: String, _ destination: Destination, _ id: String) -> some View {
        NavigationLink(value: destination) {
            Label(title, systemImage: symbol)
        }
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private func destination(for destination: Destination) -> some View {
        switch destination {
        case .history:
            SectionFeedView(
                .history, title: "History", accessibilityID: AccessibilityID.Account.history, api: api,
                empty: .init(title: "No history yet", text: "Videos you watch appear here", symbol: AppSymbol.history))
        case .watchLater:
            SectionFeedView(
                .watchLater, title: "Watch later", accessibilityID: AccessibilityID.Account.watchLater, api: api,
                empty: .init(
                    title: "Nothing saved", text: "Videos you save to Watch later appear here",
                    symbol: AppSymbol.watchLater))
        case .playlists:
            SectionFeedView(
                .playlists, title: "Playlists", accessibilityID: AccessibilityID.Account.playlists, api: api,
                empty: .init(title: "No playlists yet", text: "", symbol: AppSymbol.playlists))
        case .favorites:
            FavoritesView()
        case .channels:
            ChannelListView(api: api)
        case .settings:
            SettingsView()
        }
    }
}

// MARK: - FavoritesView

/// Device-wide favorites (LocalFavoritesStore). Swipe a row to remove it.
private struct FavoritesView: View {
    private let favorites = LocalFavoritesStore.shared

    var body: some View {
        Group {
            if favorites.videos.isEmpty {
                FeedEmptyState(
                    content: .init(
                        title: "No favorites yet", text: "Tap Favorite on a video to keep it here",
                        symbol: AppSymbol.favorite))
            } else {
                List {
                    ForEach(favorites.videos) { video in
                        VideoRow(video: video)
                    }
                    .onDelete { offsets in
                        offsets.map { favorites.videos[$0].id }.forEach(favorites.remove)
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Favorites")
    }
}
