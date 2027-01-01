// MARK: - AccessibilityID
//
// Single source of truth for accessibility identifiers added with the iPhone app shell
// (tabs, screens, watch page). Older identifiers that UI tests already rely on stay as
// literals at their call sites until those tests are rewritten.

enum AccessibilityID {
    enum Tab {
        static let featured = "tab.featured"
        static let popular = "tab.popular"
        static let subscriptions = "tab.subscriptions"
        static let account = "tab.account"
        static let search = "tab.search"
    }

    /// The bar docked to the tab bar; `player` is `audioPlayer` or `tosPlayer`.
    enum MiniPlayerBar {
        static func bar(_ player: String) -> String { "\(player).miniPlayerBar" }
        static func expandButton(_ player: String) -> String { "\(player).miniPlayer.expandButton" }
        static func playPauseButton(_ player: String) -> String { "\(player).miniPlayer.playPauseButton" }
        static func closeButton(_ player: String) -> String { "\(player).miniPlayer.closeButton" }
    }

    enum Feed {
        static let featured = "featured.list"
        static let popular = "popular.list"
        static let popularPager = "popular.pager"
        static func popularCategory(_ rawValue: String) -> String { "popular.category.\(rawValue)" }
        static let accountButton = "feed.accountButton"
        static let subscriptions = "subscriptions.list"
        static let emptyState = "feed.emptyState"
        static let emptySearchButton = "feed.emptyState.searchButton"
        static let retryButton = "feed.retryButton"
        static let endRefreshButton = "feed.end.refreshButton"
    }

    enum Search {
        static let field = "search.field"
        static let suggestionsList = "search.suggestionsList"
        static let channelRow = "search.channelRow"
        static let playlistRow = "search.playlistRow"
    }

    enum Account {
        static let list = "account.list"
        static let header = "account.header"
        static let signIn = "account.signIn"
        static let settingsButton = "account.settingsButton"
        static let history = "account.history"
        static let watchLater = "account.watchLater"
        static let liked = "account.liked"
        static let playlists = "account.playlists"
        static let favorites = "account.favorites"
        static let channels = "account.channels"
        static let addAccount = "accounts.addButton"
        static let signOut = "accounts.signOutButton"
        static func accountRow(_ id: String) -> String { "accounts.row.\(id)" }
    }

    enum Watch {
        static let page = "watch.page"
        static let title = "watch.title"
        static let autoplayToggle = "watch.autoplayToggle"
        static let stats = "watch.stats"
        static let channelRow = "watch.channelRow"
        static let subscribeButton = "watch.subscribeButton"
        static let favoriteButton = "watch.favoriteButton"
        static let playlistButton = "watch.playlistButton"
        static let shareButton = "watch.shareButton"
        static let description = "watch.description"
        static let chapters = "watch.chapters"
        static let upNext = "watch.upNext"
        static let commentsRow = "watch.commentsRow"
        static let commentsSheet = "watch.commentsSheet"
    }

    enum Channel {
        static let header = "channel.header"
        static let title = "channel.title"
        static let followButton = "channel.followButton"
        static let sponsorBlockButton = "channel.sponsorBlockButton"
    }

    enum Playlist {
        static let header = "playlist.header"
    }

    enum Player {
        static let backButton = "player.backButton"
        static let captionsMenu = "player.captionsMenu"
        static let liveButton = "player.liveButton"
        static let likeRow = "player.moreMenu.likeRow"
        static let dislikeRow = "player.moreMenu.dislikeRow"
        static let fillScreenRow = "player.moreMenu.fillScreenRow"
        static let autoplayCountdown = "player.autoplayCountdown"
        static let errorBanner = "player.errorBanner"
        static let ipBlockBanner = "player.ipBlockBanner"
        static let retryButton = "player.retryButton"
        static let toast = "player.toast"
    }

    enum TOSPlayer {
        static let backButton = "tosPlayer.backButton"
    }

    enum Settings {
        static let accountsLink = "settings.accountsLink"
        static let diagnosticsLink = "settings.diagnosticsLink"
    }
}
