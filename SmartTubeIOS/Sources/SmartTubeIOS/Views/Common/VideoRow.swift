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
// The one list row used everywhere: a 120pt 16:9 thumbnail with its duration, a
// two-line title and one "channel · 1.2M views · 3 days ago" line. Tapping plays the
// video through PlayerRouter (or `onTap` when the caller owns playback, e.g. Up next);
// the context menu carries the secondary actions.

struct VideoRow: View {
    let video: Video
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
    @State private var showPlaylistPicker = false

    private var playlistId: String? { currentPlaylistId ?? video.playlistId }

    var body: some View {
        Button {
            if let onTap { onTap() } else { playerRouter.open(video: video, api: api) }
        } label: {
            VideoRowLabel(video: video, progress: progress)
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        .accessibilityIdentifier("video.card.\(video.id)")
        .contextMenu { menu }
        .task(id: video.id) {
            progress = await VideoStateStore.shared.state(for: video.id)?.watchedFraction
            await VideoPreloadCache.shared.prefetch(
                videoId: video.id,
                sponsorCategories: store.settings.activeSponsorCategories,
                authToken: auth.accessToken,
                priority: .visible
            )
            // Idempotent; readies the BotGuard WebView (and its SOCS cookie) before a tap.
            await BotGuardWebViewRunner.shared.prepare()
        }
        .alert(item: $alert) { item in
            Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text("OK")))
        }
        .sheet(isPresented: $showPlaylistPicker) {
            PlaylistPickerSheet(
                mode: .copy, video: video, sourcePlaylistId: playlistId, api: api,
                onFinished: { result in
                    if case .failure(let error) = result {
                        alert = DownloadAlertItem(title: "Can't add to playlist", message: error.localizedDescription)
                    }
                }
            )
        }
    }

    // MARK: - Context menu

    @ViewBuilder private var menu: some View {
        let favorites = LocalFavoritesStore.shared
        let isFavorite = favorites.contains(video.id)
        Button {
            favorites.toggle(video)
        } label: {
            Label(
                isFavorite ? "Unfavorite" : "Favorite",
                systemImage: isFavorite ? AppSymbol.favoriteFilled : AppSymbol.favorite)
        }
        if auth.isSignedIn {
            if playlistId == "WL" {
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
        if let channelId = video.channelId, !channelId.isEmpty {
            Button {
                NotificationCenter.default.post(
                    name: .openChannel, object: nil,
                    userInfo: ["channelId": channelId, "channelTitle": video.channelTitle])
            } label: {
                Label("Go to channel", systemImage: AppSymbol.personRectangle)
            }
        }
    }

    private func saveToWatchLater() async {
        do {
            let setVideoId = try await api.addToWatchLater(videoId: video.id)
            WatchLaterMembershipStore.shared.markSaved(video, setVideoId: setVideoId)
        } catch {
            alert = DownloadAlertItem(title: "Can't save to Watch later", message: error.localizedDescription)
        }
    }

    private func removeFromWatchLater() async {
        // Removal is keyed by the playlist-entry token, not the video id (#122). A video
        // saved this session may be listed before YouTube indexed it; use the saved token.
        guard let setVideoId = video.setVideoId ?? WatchLaterMembershipStore.shared.setVideoId(for: video.id)
        else {
            alert = DownloadAlertItem(
                title: "Can't remove from Watch later", message: "This video's playlist entry is missing")
            return
        }
        do {
            try await api.removeFromWatchLater(setVideoId: setVideoId)
            WatchLaterMembershipStore.shared.markRemoved(video.id)
        } catch {
            alert = DownloadAlertItem(title: "Can't remove from Watch later", message: error.localizedDescription)
        }
    }
}

// MARK: - VideoRowLabel

/// The row's visuals without actions, so a NavigationLink (playlist rows) can reuse it.
struct VideoRowLabel: View {
    let video: Video
    var progress: Double? = nil

    @Environment(SettingsStore.self) private var store

    private static let thumbnailWidth: CGFloat = 120

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            thumbnail
            VStack(alignment: .leading, spacing: 4) {
                Text(displayTitle)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .accessibilityIdentifier("video.card.title")
                Text(video.metadataLine())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        // One VoiceOver stop per row: "title, channel, duration".
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let duration = video.duration.map {
            Duration.seconds($0).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        }
        return [displayTitle, video.channelTitle, duration ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private var thumbnail: some View {
        // DeArrow, then high-res, then the API URL; ThumbnailFillView walks the fallbacks.
        let highRes = store.settings.highResThumbnails && video.playlistId != video.id
        let fallbacks = highRes ? video.highResThumbnailFallbackURLs : video.thumbnailFallbackURLs
        let primary = deArrowThumbnailURL ?? (highRes ? video.maxResThumbnailURL : video.thumbnailURL)
        return ThumbnailFillView(primaryURL: primary ?? fallbacks.first, fallbackURLs: fallbacks)
            .frame(width: Self.thumbnailWidth, height: Self.thumbnailWidth * 9 / 16)
            .overlay(alignment: .bottom) {
                if let progress, progress > 0 {
                    GeometryReader { geo in
                        Color.red.frame(width: geo.size.width * progress, height: 2)
                    }
                    .frame(height: 2)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(alignment: .bottomTrailing) {
                let duration = video.formattedDuration
                if !duration.isEmpty {
                    Text(duration)
                        .font(.caption2.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 2))
                        .padding(4)
                }
            }
            .accessibilityHidden(true)
    }

    // MARK: - DeArrow

    private var deArrowThumbnailURL: URL? {
        guard store.settings.deArrowEnabled, let ts = video.deArrowThumbnailTimestamp else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(video.id)/\(Int(ts)).jpg")
    }

    private var displayTitle: String {
        if store.settings.deArrowEnabled, let title = video.deArrowTitle { return title }
        return video.title
    }
}
