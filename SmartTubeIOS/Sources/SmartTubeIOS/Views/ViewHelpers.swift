import SmartTubeIOSCore
import SwiftUI
import UIKit

// MARK: - ChannelDestination
//
// Identifiable wrapper used to drive navigationDestination(item:) for channel navigation
// triggered by the .openChannel NotificationCenter event.

struct ChannelDestination: Identifiable, Hashable {
    let channelId: String
    var id: String { channelId }
}

/// Pushes `PlaylistView` from any tab's NavigationStack.
struct PlaylistDestination: Hashable {
    let playlistId: String
    let title: String
}

// MARK: - DownloadAlertItem

/// Shared alert payload used by views that trigger video downloads.
struct DownloadAlertItem: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

// MARK: - AppSymbol
//
// Single source of truth for SF Symbol names used across the app.
// Use these constants instead of raw strings in Image(systemName:) and Label(..., systemImage:).

enum AppSymbol {
    // MARK: - Navigation tabs
    static let featured = "star"
    static let popular = "chart.bar"
    static let subscriptions = "play.square.stack"
    static let account = "person.crop.circle"
    static let search = "magnifyingglass"
    static let settings = "gearshape"

    // MARK: - Navigation / chevrons
    static let chevronLeft = "chevron.left"
    static let chevronUp = "chevron.up"
    static let chevronDown = "chevron.down"
    static let chevronRight = "chevron.right"

    // MARK: - Playback controls
    static let play = "play.fill"
    static let pause = "pause.fill"
    static let replay = "arrow.counterclockwise"
    static let previousVideo = "backward.end.fill"
    static let nextVideo = "forward.end.fill"
    static let pipEnter = "pip.enter"
    static let pipExit = "pip.exit"
    static let captions = "captions.bubble"
    static let captionsOn = "captions.bubble.fill"
    static let playbackOptions = "slider.horizontal.3"
    static let chapters = "list.bullet"
    static let more = "ellipsis"
    static let enterFullScreen = "arrow.up.left.and.arrow.down.right"
    static let exitFullScreen = "arrow.down.right.and.arrow.up.left"
    static let thumbsUp = "hand.thumbsup"
    static let thumbsDown = "hand.thumbsdown"
    static let thumbsUpFilled = "hand.thumbsup.fill"
    static let thumbsDownFilled = "hand.thumbsdown.fill"
    static let speed = "speedometer"
    static let quality = "film.stack"
    static let audioTrack = "waveform"
    static let sleepTimer = "moon.zzz"
    static let audioOnly = "headphones"
    static let fillScreen = "rectangle.arrowtriangle.2.outward"

    // MARK: - Actions
    static let checkmark = "checkmark"
    static let plus = "plus"
    static let xmark = "xmark"
    static let xmarkCircle = "xmark.circle.fill"
    static let filter = "line.3.horizontal.decrease.circle"
    static let filterActive = "line.3.horizontal.decrease.circle.fill"
    static let openExternal = "arrow.up.right"
    static let share = "square.and.arrow.up"
    static let comments = "bubble.left.and.bubble.right"
    static let watchLater = "clock"
    static let addToPlaylist = "text.badge.plus"
    static let favorite = "star"
    static let favoriteFilled = "star.fill"

    // MARK: - Library
    static let history = "clock.arrow.circlepath"
    static let playlists = "list.bullet.rectangle"
    static let channels = "person.2"

    // MARK: - Status / info
    static let warning = "exclamationmark.triangle.fill"
    static let clock = "clock"

    // MARK: - People / account
    static let person = "person.fill"
    static let personRectangle = "person.crop.rectangle"
    static let personAdd = "person.crop.circle.badge.plus"
    static let signOut = "rectangle.portrait.and.arrow.right"

    // MARK: - Content
    static let playRectangle = "play.rectangle"
    static let offline = "wifi.exclamationmark"
}

// MARK: - AppMotion

/// The app's one easing. Use it for every show/hide and slide instead of ad-hoc curves.
enum AppMotion {
    static let standard = Animation.easeOut(duration: 0.2)
    /// The player coming to rest: into a corner, or back up to the watch page.
    static let settle = Animation.spring(response: 0.5, dampingFraction: 0.95)
    /// The floating player under a finger: a touch behind it, so the window glides.
    static let follow = Animation.interactiveSpring(response: 0.2, dampingFraction: 0.9)
    /// Loaded content dissolving in over its skeleton (thumbnails, feeds, Up next).
    static let reveal = Animation.smooth(duration: 0.6)
}

// MARK: - EdgeInsets.window

extension EdgeInsets {
    /// The key window's safe area. A view under a full-bleed `.ignoresSafeArea()` reads
    /// zero from its own GeometryReader; the window's insets stay right in both orientations.
    /// Reading it from a `body` can be a dependency cycle (see WatchView).
    @MainActor static var window: EdgeInsets {
        let insets =
            UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.safeAreaInsets ?? .zero
        return EdgeInsets(top: insets.top, leading: insets.left, bottom: insets.bottom, trailing: insets.right)
    }
}
