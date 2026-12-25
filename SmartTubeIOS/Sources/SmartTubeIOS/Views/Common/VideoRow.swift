import SmartTubeIOSCore
import SwiftUI

// MARK: - Notification names

extension Notification.Name {
    /// Posted to push a channel onto the selected tab's stack.
    /// userInfo keys: "channelId", "channelTitle"
    static let openChannel = Notification.Name("com.smarttube.openChannel")
    /// Posted when a feature requests navigation to the Search tab (e.g. empty-state CTA).
    static let navigateToSearch = Notification.Name("com.smarttube.navigateToSearch")
    // hideVideoFromFeed and hideChannelFromFeed are defined in SmartTubeIOSCore/FeedFeedbackNotifications.swift
}

// MARK: - VideoRow
//
// The one video item used everywhere, in two styles:
// - `.card` (feeds, search, Up next): an inset, well-rounded 16:9 thumbnail (App Store
//   style), then the channel avatar, a two-line title and "channel · 1.2M views ·
//   3 days ago", with a ⋯ menu.
// - `.row` (library lists): a 140pt thumbnail next to the title and metadata.
// Tapping plays the video through PlayerRouter (or `onTap` when the caller owns
// playback, e.g. Up next); the menu and context menu carry the secondary actions.

struct VideoRow: View {
    enum Style { case row, card }
    /// The widest portrait iPhone (Pro Max), so portrait never changes; in landscape a
    /// card this wide still fits above the tab bar once the large title scrolls away.
    static let maxCardWidth: CGFloat = 440

    let video: Video
    var style: Style = .row
    /// false on a channel's own page: no avatar, no channel name in the metadata.
    var showsChannel = true
    /// Set inside a playlist so Watch later rows offer removal instead of saving.
    var currentPlaylistId: String? = nil
    /// Replaces the default PlayerRouter.open tap.
    var onTap: (() -> Void)? = nil

    @Environment(AuthService.self) private var auth
    @Environment(SettingsStore.self) private var store
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(\.innerTubeAPI) private var api
    @State private var progress: Double?
    @State private var alert: DownloadAlertItem?
    @State private var toast: String?
    @Environment(\.hostToast) private var hostToast
    @State private var showPlaylistPicker = false
    /// Looked up when the feed item carries no avatar (gaming cards, TV tiles).
    @State private var fetchedAvatarURL: URL?

    private var playlistId: String? { currentPlaylistId ?? video.playlistId }

    var body: some View {
        content
            .accessibilityIdentifier("video.card.\(video.id)")
            .contextMenu { menu }
            .task(id: video.id) {
                progress = await VideoStateStore.shared.state(for: video.id)?.watchedFraction
                // Only cards that stay on screen prefetch; a fast scroll-by cancels this task.
                guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
                if showsChannel, style == .card, video.channelAvatarURL == nil,
                    let channelId = video.channelId, !channelId.isEmpty
                {
                    fetchedAvatarURL = try? await api.fetchChannelThumbnailURL(channelId: channelId)
                }
                let settings = store.settings
                await VideoPreloadCache.shared.prefetch(
                    videoId: video.id,
                    sponsorCategories: settings.sponsorBlockEnabled ? settings.activeSponsorCategories : [],
                    deArrow: settings.deArrowEnabled,
                    authToken: auth.accessToken,
                    priority: .visible
                )
                // Idempotent; readies the BotGuard WebView (and its SOCS cookie) before a tap.
                await BotGuardWebViewRunner.shared.prepare()
            }
            .onDisappear { Task { await VideoPreloadCache.shared.cancelPrefetch(for: video.id) } }
            .alert(item: $alert) { item in
                Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text("OK")))
            }
            .sheet(isPresented: $showPlaylistPicker) {
                PlaylistPickerSheet(
                    mode: .copy, video: video, sourcePlaylistId: playlistId, api: api,
                    onFinished: { result in
                        switch result {
                        case .success(let playlist): showToast("Added to \(playlist.title)")
                        case .failure(let error):
                            alert = DownloadAlertItem(
                                title: "Can't add to playlist", message: error.localizedDescription)
                        }
                    }
                )
            }
            .toast(message: $toast)
    }

    @ViewBuilder private var content: some View {
        switch style {
        case .row:
            Button(action: play) {
                VideoRowLabel(video: video, progress: progress)
            }
            .buttonStyle(.plain)
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        case .card:
            VStack(alignment: .leading, spacing: 12) {
                Button(action: play) {
                    VideoThumbnail(video: video, progress: progress, cornerRadius: VideoThumbnail.cardCornerRadius)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(VideoRowLabel.accessibilityText(for: video))
                HStack(alignment: .top, spacing: 12) {
                    if showsChannel {
                        Button(action: openChannel) {
                            AvatarImage(
                                url: video.channelAvatarURL ?? fetchedAvatarURL, name: video.channelTitle, size: 36)
                        }
                        .buttonStyle(.plain)
                        .disabled(!hasChannel)
                        .accessibilityLabel(video.channelTitle)
                    }
                    Button(action: play) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(VideoRowLabel.displayTitle(for: video, settings: store.settings))
                                .font(.callout.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                                .accessibilityIdentifier("video.card.title")
                            VideoRowLabel.metadata(for: video, showsChannel: showsChannel)
                                .font(.footnote)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHidden(true)
                    Menu {
                        menu
                    } label: {
                        Image(systemName: AppSymbol.more)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .tint(.secondary)
                    .accessibilityLabel("More actions")
                    // 44 pt hit target laid out in the old 32 pt slot, so the glyph doesn't move.
                    .padding(-6)
                }
            }
            .padding(.horizontal, 16)
            // Landscape: a full-width 16:9 card is taller than the screen (QA-082).
            .frame(maxWidth: Self.maxCardWidth)
            .frame(maxWidth: .infinity)
        }
    }

    private func play() {
        if let onTap { onTap() } else { playerRouter.open(video: video, api: api) }
    }

    /// Signed-in Home tiles mostly name the channel without linking it (QA-075); the
    /// video's /next response does (usually prefetched), so those resolve on tap.
    private var hasChannel: Bool { !(video.channelId ?? "").isEmpty || !video.channelTitle.isEmpty }

    private func openChannel() {
        Task {
            var channelId = video.channelId ?? ""
            if channelId.isEmpty {
                let cached = await VideoPreloadCache.shared.consume(videoId: video.id).nextInfo?.channelId
                if let cached {
                    channelId = cached
                } else {
                    channelId = (try? await api.fetchNextInfo(videoId: video.id))?.channelId ?? ""
                }
            }
            guard !channelId.isEmpty else {
                alert = DownloadAlertItem(title: "Can't open channel", message: "Check your connection and try again")
                return
            }
            NotificationCenter.default.post(
                name: .openChannel, object: nil,
                userInfo: ["channelId": channelId, "channelTitle": video.channelTitle])
        }
    }

    // MARK: - Context menu

    @ViewBuilder private var menu: some View {
        let favorites = LocalFavoritesStore.shared
        let isFavorite = favorites.contains(video.id)
        Button {
            favorites.toggle(video)
            showToast(isFavorite ? "Removed from Favorites" : "Added to Favorites")
        } label: {
            Label(
                isFavorite ? "Unfavorite" : "Favorite",
                systemImage: isFavorite ? AppSymbol.favoriteFilled : AppSymbol.favorite)
        }
        if auth.isSignedIn {
            let membership = WatchLaterMembershipStore.shared
            // Saved from this app, token or not: YouTube's add response rarely returns one (QA-022).
            if playlistId == "WL" || membership.contains(video.id) {
                Button(role: .destructive) {
                    Task { await removeFromWatchLater() }
                } label: {
                    Label("Remove from Watch later", systemImage: AppSymbol.watchLater)
                }
            } else {
                Button {
                    Task { await saveToWatchLater() }
                } label: {
                    Label("Save to Watch later", systemImage: AppSymbol.watchLater)
                }
            }
            Button {
                showPlaylistPicker = true
            } label: {
                Label("Add to playlist", systemImage: AppSymbol.addToPlaylist)
            }
        }
        if let url = video.shareURL {
            ShareLink(item: url) {
                Label("Share", systemImage: AppSymbol.share)
            }
        }
        if hasChannel {
            Button(action: openChannel) {
                Label("Go to channel", systemImage: AppSymbol.personRectangle)
            }
        }
    }

    private func saveToWatchLater() async {
        do {
            let setVideoId = try await api.addToWatchLater(videoId: video.id)
            WatchLaterMembershipStore.shared.markSaved(video, setVideoId: setVideoId)
            showToast("Saved to Watch later")
        } catch {
            alert = DownloadAlertItem(title: "Can't save to Watch later", message: error.localizedDescription)
        }
    }

    private func removeFromWatchLater() async {
        // Removal is keyed by the playlist-entry token, not the video id (#122). A video
        // saved this session may be listed before YouTube indexed it; use the saved token,
        // else look the entry up in Watch later itself (QA-022).
        do {
            var token = WatchLaterMembershipStore.shared.removalToken(for: video, in: playlistId)
            if token == nil { token = try await api.watchLaterEntryToken(videoId: video.id) }
            guard let setVideoId = token else {
                alert = DownloadAlertItem(
                    title: "Can't remove from Watch later", message: "This video's playlist entry is missing")
                return
            }
            try await api.removeFromWatchLater(setVideoId: setVideoId)
            WatchLaterMembershipStore.shared.markRemoved(video.id)
            showToast("Removed from Watch later")
        } catch {
            alert = DownloadAlertItem(title: "Can't remove from Watch later", message: error.localizedDescription)
        }
    }

    /// The host's toast when it has one: a Watch later row leaves the list on removal and
    /// would take its own toast with it (QA-098).
    private func showToast(_ message: String) {
        if let hostToast { hostToast.wrappedValue = message } else { toast = message }
    }
}

// MARK: - VideoRowLabel

/// The row's visuals without actions, so a NavigationLink (playlist rows) can reuse it.
struct VideoRowLabel: View {
    static let thumbnailWidth: CGFloat = 140

    let video: Video
    var progress: Double? = nil

    @Environment(SettingsStore.self) private var store

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VideoThumbnail(video: video, progress: progress)
                .frame(width: Self.thumbnailWidth)
            VStack(alignment: .leading, spacing: 4) {
                Text(Self.displayTitle(for: video, settings: store.settings))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .accessibilityIdentifier("video.card.title")
                // No empty line when there is nothing to say (playlist rows without a count, QA-056).
                if !video.channelTitle.isEmpty || !video.statsLine().isEmpty {
                    Self.metadata(for: video).font(.caption)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        // One VoiceOver stop per row: "title, channel, duration".
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityText(for: video))
    }

    /// "channel · 1.2M views · 3 days ago" on one line: views and age keep their width and a
    /// long channel name truncates (QA-035, QA-072). Read as "channel, stats" (QA-092).
    static func metadata(for video: Video, showsChannel: Bool = true) -> some View {
        let channel = showsChannel ? video.channelTitle : ""
        let stats = video.statsLine()
        return HStack(spacing: 0) {
            Text(channel)
            Text(channel.isEmpty || stats.isEmpty ? stats : " · " + stats).layoutPriority(1)
        }
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([channel, stats].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    static func displayTitle(for video: Video, settings: AppSettings) -> String {
        if settings.deArrowEnabled, let title = video.deArrowTitle { return title }
        return video.title
    }

    static func accessibilityText(for video: Video) -> String {
        let duration = video.duration.map {
            Duration.seconds($0).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        }
        return [video.title, video.channelTitle, duration ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

// MARK: - VideoThumbnail

/// 16:9 thumbnail with the duration (or Live / Upcoming) badge and the watched-progress bar.
/// Fills the width it is given.
struct VideoThumbnail: View {
    /// Card thumbnails: inset 16 pt from the screen edge with this radius, like App Store cards.
    static let cardCornerRadius: CGFloat = 20
    /// Row thumbnails (library lists, channel playlists).
    static let rowCornerRadius: CGFloat = 12

    let video: Video
    var progress: Double? = nil
    var cornerRadius: CGFloat = VideoThumbnail.rowCornerRadius

    @Environment(SettingsStore.self) private var store

    var body: some View {
        // DeArrow, then high-res, then the API URL; ThumbnailFillView walks the fallbacks.
        let highRes = store.settings.highResThumbnails && video.playlistId != video.id
        let fallbacks = highRes ? video.highResThumbnailFallbackURLs : video.thumbnailFallbackURLs
        let primary = deArrowThumbnailURL ?? (highRes ? video.maxResThumbnailURL : video.thumbnailURL)
        Color(.secondarySystemFill)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay { ThumbnailFillView(primaryURL: primary ?? fallbacks.first, fallbackURLs: fallbacks) }
            .overlay(alignment: .bottom) {
                if let progress, progress > 0 {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Color.white.opacity(0.35)
                            Color.red.frame(width: geo.size.width * min(progress, 1))
                        }
                    }
                    .frame(height: 3)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            // Lifts the image off the background, like App Store artwork.
            .shadow(color: .black.opacity(0.14), radius: cornerRadius / 2, y: cornerRadius / 5)
            // Keeps the badge clear of the rounded corner.
            .overlay(alignment: .bottomTrailing) { badge.padding(cornerRadius / 2) }
            .accessibilityHidden(true)
    }

    @ViewBuilder private var badge: some View {
        let text = video.isLive ? "Live" : video.isUpcoming ? "Upcoming" : video.formattedDuration
        if !text.isEmpty {
            Text(text)
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private var deArrowThumbnailURL: URL? {
        guard store.settings.deArrowEnabled, let ts = video.deArrowThumbnailTimestamp else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(video.id)/\(Int(ts)).jpg")
    }
}
