import SmartTubeIOSCore
import SwiftUI

// MARK: - AccountSwitcherView
//
// Lists every signed-in Google account and the channels of the active one.
// Tapping an account switches to it; feeds reload on `.activeChannelDidChange`.

/// The switcher as a sheet; Settings pushes `AccountSwitcherView` instead.
struct AccountSwitcherSheet: View {
    var body: some View {
        NavigationStack {
            AccountSwitcherView()
                .navigationBarTitleDisplayMode(.inline)
        }
        .swipeToCloseSheet()
    }
}

struct AccountSwitcherView: View {
    @Environment(AuthService.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @State private var showSignIn = false

    var body: some View {
        List {
            Section {
                ForEach(auth.accounts) { account in
                    accountRow(account)
                }
                .onDelete { offsets in
                    let ids = offsets.map { auth.accounts[$0].id }
                    Task {
                        for id in ids { await auth.signOut(id: id) }
                    }
                }
                Button {
                    showSignIn = true
                } label: {
                    Label("Add account", systemImage: AppSymbol.personAdd)
                }
                .accessibilityIdentifier(AccessibilityID.Account.addAccount)
            }
            if auth.channels.count > 1 {
                Section("Channels") {
                    ForEach(auth.orderedChannels) { ChannelRow(channel: $0) }
                }
            }
            if auth.activeAccountID != nil {
                Section {
                    Button(role: .destructive) {
                        auth.signOut()
                    } label: {
                        Label("Sign out of this account", systemImage: AppSymbol.signOut)
                    }
                    .accessibilityIdentifier(AccessibilityID.Account.signOut)
                }
            }
        }
        .navigationTitle("Accounts")
        .sheet(isPresented: $showSignIn) { SignInView() }
        .task(id: auth.activeAccountID) { await auth.loadChannelsIfNeeded() }
        // Nothing left to switch to once the last account is signed out.
        .onChange(of: auth.accounts.isEmpty) { _, isEmpty in
            if isEmpty { dismiss() }
        }
    }

    private func accountRow(_ account: StoredAccount) -> some View {
        Button {
            Task { await auth.switchAccount(id: account.id) }
        } label: {
            HStack(spacing: 12) {
                AvatarImage(url: account.avatarURL)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.name ?? "Google account")
                        .foregroundStyle(.primary)
                    if let email = account.email {
                        Text(email)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if account.id == auth.activeAccountID {
                    Image(systemName: AppSymbol.checkmark)
                        .foregroundStyle(.tint)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(account.id == auth.activeAccountID ? .isSelected : [])
        .accessibilityIdentifier(AccessibilityID.Account.accountRow(account.id))
    }
}
