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
                    Button("Sign in") { showSignIn = true }
                        .accessibilityIdentifier(AccessibilityID.Account.signIn)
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
        .accessibilityIdentifier(AccessibilityID.Account.list)
        .navigationTitle("Account")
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

    private var header: some View {
        Button {
            showAccounts = true
        } label: {
            HStack(spacing: 12) {
                AvatarImage(url: auth.accountAvatarURL)
                VStack(alignment: .leading, spacing: 4) {
                    Text(auth.accountName ?? "Google account")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                    if let channel = auth.activeChannel?.name, channel != auth.accountName {
                        Text(channel)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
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
                emptyText: "Videos you watch appear here")
        case .watchLater:
            SectionFeedView(
                .watchLater, title: "Watch later", accessibilityID: AccessibilityID.Account.watchLater, api: api)
        case .playlists:
            SectionFeedView(
                .playlists, title: "Playlists", accessibilityID: AccessibilityID.Account.playlists, api: api,
                emptyText: "No playlists yet")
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
                FeedEmptyState(text: "Videos you favorite appear here")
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
