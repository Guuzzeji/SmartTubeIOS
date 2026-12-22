import SmartTubeIOSCore
import SwiftUI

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
    static let channel = "person.crop.circle.fill"
    static let settings = "gearshape"

    // MARK: - Navigation / chevrons
    static let chevronLeft = "chevron.left"
    static let chevronDown = "chevron.down"
    static let chevronRight = "chevron.right"

    // MARK: - Playback controls
    static let play = "play.fill"
    static let pause = "pause.fill"
    static let replay = "arrow.counterclockwise"
    static let pipEnter = "pip.enter"
    static let pipExit = "pip.exit"
    static let captions = "captions.bubble"
    static let captionsOn = "captions.bubble.fill"
    static let playbackOptions = "slider.horizontal.3"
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

    /// "gobackward.10" / "goforward.10" — SF Symbols ships these for 5, 10, 15, 30, 45, 60, 75, 90.
    static func seek(seconds: Int) -> String {
        seconds < 0 ? "gobackward.\(-seconds)" : "goforward.\(seconds)"
    }

    // MARK: - Actions
    static let checkmark = "checkmark"
    static let xmark = "xmark"
    static let xmarkCircle = "xmark.circle.fill"
    static let filter = "line.3.horizontal.decrease.circle"
    static let filterActive = "line.3.horizontal.decrease.circle.fill"
    static let fillQuery = "arrow.up.left"
    static let openExternal = "arrow.up.right"
    static let share = "square.and.arrow.up"
    static let copyDoc = "doc.on.doc"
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
    static let qrcode = "qrcode"

    // MARK: - People / account
    static let person = "person.fill"
    static let personRectangle = "person.crop.rectangle"
    static let personAdd = "person.crop.circle.badge.plus"
    static let signOut = "rectangle.portrait.and.arrow.right"

    // MARK: - Content
    static let tvMediabox = "tv.and.mediabox"
    static let playRectangle = "play.rectangle"
    static let offline = "wifi.exclamationmark"
}

// MARK: - AppMotion

/// The app's one easing. Use it for every show/hide and slide instead of ad-hoc curves.
enum AppMotion {
    static let standard = Animation.easeOut(duration: 0.2)
    /// Physical moves the finger drives (the mini player snapping to a corner).
    static let snap = Animation.spring(response: 0.35, dampingFraction: 0.85)
}

// MARK: - StatusBarFade

/// Fades content that scrolls under the status bar on screens without a navigation
/// bar, standing in for the system's scroll-edge effect. Place it in a top overlay.
struct StatusBarFade: View {
    var body: some View {
        GeometryReader { geo in
            let inset = geo.safeAreaInsets.top
            LinearGradient(
                stops: [
                    .init(color: Color(.systemBackground), location: 0),
                    .init(color: Color(.systemBackground), location: inset / (inset + 24)),
                    .init(color: Color(.systemBackground).opacity(0), location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: inset + 24)
            .offset(y: -inset)
        }
        .frame(height: 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
