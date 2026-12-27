import SmartTubeIOSCore
import SwiftUI

// MARK: - SettingsView
//
// The few preferences left: playback quality, background play, PiP, history,
// SponsorBlock, DeArrow and crash reporting. Accounts live behind the first row.

public struct SettingsView: View {
    @Environment(AuthService.self) private var auth
    @Environment(SettingsStore.self) private var store
    @State private var showSignIn = false
    @State private var confirmClearHistory = false
    private let history = LocalWatchHistoryStore.shared

    public init() {}

    public var body: some View {
        Form {
            accountSection
            playbackSection
            historySection
            sponsorBlockSection
            deArrowSection
            aboutSection
        }
        // A solid bar: the soft default edge let rows read through the title (QA-044).
        .scrollEdgeEffectStyle(.hard, for: .top)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        // Settings and the pages it opens hide the tab bar; it returns on the way back.
        .toolbar(.hidden, for: .tabBar)
        .sheet(isPresented: $showSignIn) { SignInView() }
    }

    // MARK: - Account

    private var accountSection: some View {
        Section {
            if auth.isSignedIn {
                NavigationLink {
                    AccountSwitcherView().toolbar(.hidden, for: .tabBar)
                } label: {
                    LabeledContent("Accounts", value: auth.accountName ?? "")
                }
                .accessibilityIdentifier(AccessibilityID.Settings.accountsLink)
            } else {
                Button("Sign in") { showSignIn = true }
                    .accessibilityIdentifier("settings.signInButton")
            }
        }
    }

    // MARK: - Playback

    private var playbackSection: some View {
        @Bindable var store = store
        return Section("Playback") {
            Picker("Quality on Wi-Fi", selection: $store.settings.preferredQuality) {
                ForEach(AppSettings.VideoQuality.allCases, id: \.self) { q in
                    Text(q == .auto ? "Auto" : q.rawValue).tag(q)
                }
            }
            .accessibilityIdentifier("settings.qualityPicker")
            Picker("Quality on cellular", selection: $store.settings.cellularQuality) {
                ForEach(AppSettings.VideoQuality.allCases, id: \.self) { q in
                    Text(q == .auto ? "Auto" : q.rawValue).tag(q)
                }
            }
            .accessibilityIdentifier("settings.cellularQualityPicker")
            Toggle("Autoplay next video", isOn: $store.settings.autoplayEnabled)
            if store.settings.autoplayEnabled {
                Picker("Wait before next video", selection: $store.settings.autoplayDelay) {
                    Text("Don't wait").tag(0)
                    ForEach([3, 5, 10, 15], id: \.self) { Text("\($0) seconds").tag($0) }
                }
                .accessibilityIdentifier("settings.autoplayDelayPicker")
            }
            Toggle("Background play", isOn: $store.settings.backgroundPlaybackEnabled)
            Toggle("Picture in Picture", isOn: $store.settings.pipEnabled)
            Toggle("Hide watched videos in Featured", isOn: $store.settings.hideWatchedVideos)
                .accessibilityIdentifier("settings.hideWatchedToggle")
        }
    }

    // MARK: - History

    private var historySection: some View {
        @Bindable var store = store
        return Section {
            Toggle(
                "Save watch history",
                isOn: Binding(
                    get: { store.settings.historyState == .enabled },
                    set: { store.settings.historyState = $0 ? .enabled : .disabled }
                ))
            // Signed in, Account > History also lists YouTube's history, which this leaves (QA-079).
            Button(auth.isSignedIn ? "Clear history on this iPhone" : "Clear watch history", role: .destructive) {
                confirmClearHistory = true
            }
            .disabled(history.entries.isEmpty)
            .accessibilityIdentifier("settings.clearLocalHistoryButton")
            .confirmationDialog(
                "Clear the watch history on this iPhone?", isPresented: $confirmClearHistory, titleVisibility: .visible
            ) {
                Button("Clear watch history", role: .destructive) { history.clear() }
            } message: {
                if auth.isSignedIn { Text("Your YouTube watch history stays in your account.") }
            }
        } header: {
            Text("History")
        } footer: {
            Text(
                auth.isSignedIn
                    ? "History is kept on this iPhone. Account > History also shows your YouTube history, which clearing here leaves in place. YouTube may not record watches to your account."
                    : "History is kept on this iPhone. YouTube may not record watches to your account.")
        }
    }

    // MARK: - SponsorBlock

    private var sponsorBlockSection: some View {
        @Bindable var store = store
        return Section {
            Toggle("SponsorBlock", isOn: $store.settings.sponsorBlockEnabled)
                .accessibilityIdentifier("settings.sponsorBlockToggle")

            if store.settings.sponsorBlockEnabled {
                ForEach(SponsorSegment.Category.allCases, id: \.self) { cat in
                    HStack {
                        Circle()
                            .fill(cat.color)
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                        Picker(
                            cat.displayName,
                            selection: Binding(
                                get: { store.settings.sponsorBlockActions[cat] ?? .nothing },
                                set: { store.settings.sponsorBlockActions[cat] = $0 }
                            )
                        ) {
                            Text("Skip").tag(AppSettings.SponsorBlockAction.skip)
                            Text("Show button").tag(AppSettings.SponsorBlockAction.showToast)
                            Text("Nothing").tag(AppSettings.SponsorBlockAction.nothing)
                        }
                        .accessibilityIdentifier("settings.sponsorBlock.\(cat.rawValue)")
                    }
                }

                // Minimum segment duration
                Picker("Shortest segment", selection: $store.settings.sponsorBlockMinSegmentDuration) {
                    Text("Off").tag(0.0)
                    Text("1s").tag(1.0)
                    Text("2s").tag(2.0)
                    Text("5s").tag(5.0)
                    Text("10s").tag(10.0)
                }

                // Excluded channels
                NavigationLink("Excluded channels (\(store.settings.sponsorBlockExcludedChannels.count))") {
                    SponsorBlockExcludedChannelsView().toolbar(.hidden, for: .tabBar)
                }
                .accessibilityIdentifier("settings.sponsorBlockExcludedChannels")
            }
        } header: {
            Text("SponsorBlock")
        } footer: {
            Text("Skip jumps past a segment. Show button lets you choose. Nothing plays through.")
        }
    }

    // MARK: - DeArrow

    private var deArrowSection: some View {
        @Bindable var store = store
        return Section {
            Toggle("DeArrow", isOn: $store.settings.deArrowEnabled)
        } footer: {
            Text("Replaces clickbait titles and thumbnails with ones from the community.")
        }
    }

    // MARK: - About

    private var aboutSection: some View {
        @Bindable var store = store
        return Section {
            NavigationLink("Playback diagnostics") { PlaybackDiagnosticsView().toolbar(.hidden, for: .tabBar) }
                .accessibilityIdentifier(AccessibilityID.Settings.diagnosticsLink)
            Toggle(
                "Share crash reports",
                isOn: Binding(
                    get: { !store.settings.disableAnalytics },
                    set: { store.settings.disableAnalytics = !$0 }
                )
            )
            .accessibilityIdentifier("settings.disableAnalyticsToggle")
            LabeledContent("Version", value: appVersion)
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("Crash reporting changes take effect after a restart.")
                Text(verbatim: "UncTube: what if MrBeast and YouTube Shorts didn't exist in 2027?")
            }
        }
    }

    private var appVersion: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(v) (\(b))"
    }
}

// MARK: - SponsorBlockExcludedChannelsView

/// Lists channels excluded from SponsorBlock processing.
/// Channels can be added from ChannelView and removed here via swipe-to-delete.
struct SponsorBlockExcludedChannelsView: View {
    @Environment(SettingsStore.self) private var store

    var body: some View {
        @Bindable var store = store
        let sortedChannels = store.settings.sponsorBlockExcludedChannels
            .sorted { $0.value.localizedCompare($1.value) == .orderedAscending }
        return List {
            if sortedChannels.isEmpty {
                Text("Exclude a channel from its page's More menu")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(sortedChannels, id: \.key) { channelId, title in
                    Text(title)
                }
                .onDelete { indices in
                    let ids = indices.map { sortedChannels[$0].key }
                    ids.forEach { store.settings.sponsorBlockExcludedChannels.removeValue(forKey: $0) }
                }
            }
        }
        .navigationTitle("Excluded channels")
        .toolbar(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Nothing to edit in an empty list (QA-080).
            if !sortedChannels.isEmpty { EditButton() }
        }
    }
}
