# SmartTube iOS UI test matrix

Paths below are relative to `SmartTubeIOS/Sources/SmartTubeIOS/` unless stated. Line numbers are from a read of the source on 2026-12-23. "Signed-in only?" means the control is hidden or disabled when signed out. "(literal)" marks an accessibility ID written inline at the call site instead of in `AccessibilityID.swift`.

Cross-cutting facts for the tester:
- The app has 5 tabs. Each tab has its own `NavigationStack`. Channel and Playlist destinations push inside the selected tab's stack (`RootView.swift:160-175`).
- The `TabView` is mirrored right-to-left so the minimized tab bar sits bottom-right. Tabs are declared in reverse, so they read left to right as Featured, Popular, Subscriptions, Account, Search (`RootView.swift:98-102`).
- The tab bar minimizes on scroll down (`.tabBarMinimizeBehavior(.onScrollDown)`).
- There are two player pipelines, and only one is active at a time (`PlayerRouter.swift:26-50`).
  - **AVPlayer** is the default. `WatchView` is presented full screen. Minimized, a video floats over the app (`MiniPlayerView`); audio only docks to the tab-bar bottom accessory (`AudioMiniPlayerView`).
  - **TOS** is a WKWebView embed. It is used only when AVPlayer exhausts its streams for a video (`fallbackVideoId`). Its mini bar lives in the tab-bar bottom accessory.
- `PlayerStateStore.presentation` is `.hidden`, `.miniPlayer` or `.fullScreen` (`PlayerStateStore.swift:55`).
- Toasts auto-dismiss after 2 s (`Views/Common/ToastModifier.swift`).

## Shared components

These are reused by many screens. Test them once per host screen.

### VideoRow (`Views/Common/VideoRow.swift:22`)
It has a `.card` style (feeds, search, Up next, channel videos) and a `.row` style (Favorites, Playlist). Container ID is `video.card.<videoId>` (literal). Title text is `video.card.title` (literal).

| Control | AccessibilityID | Expected behaviour | Signed-in only? |
|---|---|---|---|
| Thumbnail button | label "title, channel, duration" | Plays via `playerRouter.open`, or the caller's `onTap` (search, playlist and Up next override it). A red progress bar shows when the video was partly watched. | No |
| Title/metadata button | hidden from VoiceOver | Same as thumbnail. | No |
| Channel avatar button (card style, hidden when `showsChannel` is false) | hidden | Posts `.openChannel`, which pushes ChannelView in the selected tab. Disabled when `channelId` is empty. | No |
| "More actions" menu (⋯, card style only) | label "More actions" | Same items as the context menu. | Partly |
| Long-press context menu (both styles) | none | See items below. | Partly |
| Menu: Favorite / Unfavorite | none | Toggles `LocalFavoritesStore`. | No |
| Menu: Save to Watch later | none | `api.addToWatchLater`. On error, alert "Can't save to Watch later". | Yes |
| Menu: Remove from Watch later (destructive, shown when `playlistId == "WL"`) | none | Removal uses the `setVideoId` token. If the token is missing, alert "Can't remove from Watch later". | Yes |
| Menu: Add to playlist | none | Opens PlaylistPickerSheet (`.copy` mode). | Yes |
| Menu: Share (ShareLink) | none | Share sheet for the video URL. | No |
| Menu: Go to channel | none | Posts `.openChannel`. Hidden when there is no `channelId`. | No |

Playlist placeholder items in feeds (`video.playlistId == video.id`) render as a `NavigationLink` to PlaylistView instead of a VideoRow. See `BrowseFeedList.swift:57-67`.

### BrowseFeedList (`Views/Common/BrowseFeedList.swift:10`)
Used by Featured, Popular, Subscriptions, History, Watch later and Playlists. Container ID is passed in by the host screen.

| Control | AccessibilityID | Expected behaviour | Signed-in only? |
|---|---|---|---|
| Pull-to-refresh | none | `loadContent(refresh: true)`. | No |
| Infinite scroll | none | When the last video appears, `vm.loadMoreIfNeeded`. A skeleton card shows while loading. | No |
| Empty state (`FeedEmptyState`, `:140`) | `feed.emptyState` | Shows the section's empty text. It is also scrollable, so pull-to-refresh works on it. | No |
| Load-failure state | `feed.emptyState` | Title "Can't load videos", text "Check your connection, then pull to retry". | No |
| "Find channels" button (empty state, Subscriptions and Channels only) | `feed.emptyState.searchButton` | Posts `.navigateToSearch`, which switches to the Search tab. | No |

### AccountToolbarButton (`BrowseFeedList.swift:104`)
Top-right on the Featured, Popular and Subscriptions roots (via `tabRootHeader`, `:78`). ID is `feed.accountButton`.
- Signed out: it shows a person icon with label "Sign in", and tapping opens SignInView as a sheet.
- Signed in: it shows the avatar with the account name as its label, and tapping opens AccountSwitcherSheet. Swipe down to close.

## Tab: Featured
- File: `Views/Featured/FeaturedView.swift:10`. It is a `BrowseFeedList` over the shared app-wide `BrowseViewModel`, which stays on `.home`.
- Reached: tab `tab.featured` (the default tab, or `--uitesting-tab=featured`).
- The `.activeChannelDidChange` notification (account/channel switch) also forces this tab selected (`RootView.swift:109`).
- Loads once when `videoGroups` is empty and nothing is loading.

| Control | AccessibilityID | Expected behaviour | Signed-in only? |
|---|---|---|---|
| Tab button | `tab.featured` | Selects Featured. | No |
| Feed list | `featured.list` | Scrolls. Shared behaviour is in the BrowseFeedList table. | No |
| Account toolbar button | `feed.accountButton` | See AccountToolbarButton. | No |
| Rows, pull-to-refresh, pagination | none | See VideoRow and BrowseFeedList. | No |
| Refresh button (end of the feed) | `feed.end.refreshButton` | Loads a new feed from the top. | Yes |

Signed-in vs signed-out: signed in shows only the account's YouTube home (`HomeFeed`) as one flat list that ends with "You're all caught up". Signed out shows the view model's topic-channel mix, with no sign-in prompt.

## Tab: Popular
- File: `Views/Popular/PopularView.swift:13`. Categories, in order: Music, Gaming, Live, Sports (`:14`).
- Each category has its own `BrowseViewModel`, so paging back is instant.
- Reached: tab `tab.popular`.

| Control | AccessibilityID | Expected behaviour | Signed-in only? |
|---|---|---|---|
| Tab button | `tab.popular` | Selects Popular. | No |
| Horizontal drag on the feed (`HorizontalPan`, `:92+`) | `popular.pager` (on the pager container) | Finger-tracked paging to the next or previous category. It commits if the drag exceeds a third of the width, or on a fling (>48pt and >800pt/s). Otherwise it springs back. The nav title (the category name) cross-fades at 50%. Rubber-bands at the first and last category. It only begins when the drag is more than 2x horizontal, and it coexists with vertical scrolling. | No |
| Feed list | `popular.list` | Per-category feed. Same IDs on both pages while dragging. | No |
| Account toolbar button | `feed.accountButton` | See above. | No |
| Pull-to-refresh and pagination | none | Per category. | No |

Signed-in vs signed-out: no difference (public categories).

## Tab: Subscriptions
- File: `Views/Subscriptions/SubscriptionsView.swift:9`, built on `Views/Common/SectionFeedView.swift:9` (`.subscriptions`, `isTabRoot: true`).
- Reached: tab `tab.subscriptions`.
- Reloads whenever `auth.accessToken` changes (`.task(id:)`, `SectionFeedView.swift:40`).

| Control | AccessibilityID | Expected behaviour | Signed-in only? |
|---|---|---|---|
| Tab button | `tab.subscriptions` | Selects Subscriptions. | No |
| Feed list | `subscriptions.list` | Subscriptions feed. | No |
| Empty state "No subscriptions yet" | `feed.emptyState` | Text: "New videos from channels you subscribe to appear here". | No |
| "Find channels" | `feed.emptyState.searchButton` | Jumps to the Search tab. | No |
| Account toolbar button | `feed.accountButton` | See above. | No |

Signed-in vs signed-out:
- Signed in uses the FEsubscriptions feed.
- Signed out uses the on-device `LocalSubscriptionFeedService` feed of locally followed channels. It is populated by the Subscribe button's signed-out "follow" path. See the SubscribeButton section.

## Tab: Account
- File: `Views/Account/AccountView.swift:10`. It is a `List`, ID `account.list`. Title is "Account" (inline-large).
- Reached: tab `tab.account`.
- Sub-destinations are enum-based pushes. Each of Settings, Favorites and Channels is a push inside the Account stack.

| Control | AccessibilityID | Expected behaviour | Signed-in only? |
|---|---|---|---|
| Tab button | `tab.account` | Selects Account. | No |
| Settings (toolbar gear, label "Settings") | `account.settingsButton` | Pushes SettingsView. | No |
| "Sign in" prominent button (signed-out header) | `account.signIn` | Opens SignInView as a sheet. | Signed-out only |
| Header button (avatar, name, "Switch account" or the channel name) | `account.header` | Opens AccountSwitcherSheet. Swipe down to close. Hint: "Switch account or channel". | Yes |
| History | `account.history` | Pushes `SectionFeedView(.history)`. Empty state "No history yet". | No (signed-out shows local history) |
| Watch later | `account.watchLater` | Pushes `SectionFeedView(.watchLater)`. Empty state "Nothing saved". | Yes |
| Liked videos | `account.liked` | Pushes PlaylistView with playlistId "LL". | Yes |
| Playlists | `account.playlists` | Pushes `SectionFeedView(.playlists)`. Empty state "No playlists yet". Items push PlaylistView. | Yes |
| Favorites | `account.favorites` | Pushes FavoritesView (below). | No |
| Channels | `account.channels` | Pushes ChannelListView (below). | No |

Signed-in vs signed-out:
- Signed out: a signed-out header with a "Sign in" button, plus only History, Favorites and Channels. The copy says "Favorites and history work without an account."
- Signed in: a header button plus Watch later, Liked videos and Playlists.

### Favorites (private struct in `AccountView.swift:164`)
- Empty state "No favorites yet", text "Tap Favorite on a video to keep it here".
- Otherwise a `List` of `.row` VideoRows.
- **Swipe-to-delete** (`onDelete`) removes a favorite from `LocalFavoritesStore`.
- No accessibility ID on the list (only the `account.favorites` link).

### Channels list (`Views/Channel/ChannelListView.swift:9`)
- Title "Channels". No dedicated ID.
- Rows are `NavigationLink` to ChannelDestination: avatar, name, subscriber count.
- Pull-to-refresh.
- Empty state "No channels yet" has a "Find channels" button (`feed.emptyState.searchButton`).
- Signed in lists account-subscribed channels. Signed out lists on-device followed channels.
- Reloads on token change.

## Account switcher (sheet or Settings push)
- File: `Views/Account/AccountSwitcherView.swift:9`. Title "Accounts".
- Reached from:
  - the `account.header` sheet,
  - `feed.accountButton` when signed in (sheet),
  - Settings > Accounts (push, `settings.accountsLink`).

| Control | AccessibilityID | Expected behaviour | Signed-in only? |
|---|---|---|---|
| Account row | none (selected trait + checkmark on the active one) | `switchAccount(id:)`. Posts `.activeChannelDidChange`, so the app jumps to Featured. | Yes |
| Swipe-to-delete on an account row | none | `auth.signOut(id:)` for that account. | Yes |
| "Add account" | `accounts.addButton` | Opens SignInView as a sheet. | Yes |
| Channels section (only if `auth.channels.count > 1`) with ChannelRow buttons | none | `auth.selectChannel(channel)`. Shows "Primary account" caption and a checkmark for the active channel. | Yes |
| "Sign out of this account" (destructive; shown if `activeAccountID != nil`) | none | `auth.signOut()`. | Yes |
| Grabber (sheet contexts) | none | Swiping down closes the sheet. No Done button. | Yes |

## Sign in (sheet)
- File: `Views/Common/SignInView.swift:9`.
- Reached from:
  - `account.signIn`,
  - `feed.accountButton` (signed out),
  - Settings "Sign in",
  - Add account,
  - the player error banner "Sign in".
- It calls `auth.beginSignIn()` on appear. This is the Google device-code flow.
- It auto-dismisses when `auth.isSignedIn` flips or `activeAccountID` becomes non-nil.

| Control | AccessibilityID | Expected behaviour | Signed-in only? |
|---|---|---|---|
| Loading state | none | Spinner and "Getting your sign-in code". | No |
| "Open sign-in page" | `signIn.openPageButton` (literal) | Copies the user code to the pasteboard and opens the verification URL with `user_code` pre-filled. | No |
| Step 2 "Come back here" | none | Spinner and text. Closes itself on success. | No |
| Countdown label | none | "Code expires in m:ss". On expiry it shows "Code expired" and, after 3 s, fetches a new code automatically. | No |
| "Get a new code" | none | Restarts `beginSignIn`. | No |
| Grabber | none | Swiping down closes the sheet and calls `auth.cancelSignIn()`. No Cancel button. | No |
| Error alert "Can't sign in" | none | "Try again" retries. "Cancel" clears the error. | No |

Gap: Get a new code and the error alert have no accessibility IDs. Tests must match by label.

## Tab: Search
- File: `Views/Search/SearchView.swift:11` (body at `:22`).
- Reached: tab `tab.search`. Also reached through `.navigateToSearch` ("Find channels" buttons).
- The view model (`SearchViewModel`) is app-wide, so state persists across tab switches.
- Four states, in priority order:
  1. Suggestions list (field focused and query non-empty).
  2. Results (loading, or results non-empty), with the nav bar hidden.
  3. `ContentUnavailableView.search` (submitted with no results).
  4. Browse view (default).

| Control | AccessibilityID | Expected behaviour | Signed-in only? |
|---|---|---|---|
| Tab button | `tab.search` | Selects Search. | No |
| Search field "Search YouTube" | `search.field` | Submit label "search". Return runs `vm.search()` and dismisses the keyboard. Autocorrect is off. | No |
| Clear (x) button | label "Clear search" | Clears the query and refocuses the field. | No |
| Filter button | `search.filterButton` (literal) | Opens SearchFilterSheet. The icon changes when a filter is active. | No |
| Suggestions list (appears while typing) | none | Up to 3 matching history entries plus API suggestions. Tapping one runs a search. | No |
| Browse container | `search.suggestionsContainer` (literal) | Default state. Scroll dismisses the keyboard. | No |
| Recent "Clear" | `search.history.clearAll` (literal) | `vm.clearHistory()`. | No |
| Recent row | `search.history.<query>` (literal) | Runs a search for that query. Up to 6 shown. | No |
| Recent row "x" | label "Remove <query> from history" | Removes that entry. | No |
| Browse category tiles | `search.browse.<Title>` (literal) | Searches the category name. Titles: Music, Gaming, News, Sports, Movie trailers, Podcasts, Science, Cooking. | No |
| Filter chip "x" (shown when the filter is non-default) | label "Remove filter" | Resets that single facet and re-searches. Facets: sort, upload date, type, duration. | No |
| Results list | `search.results` (literal) | Rows are card VideoRows. Tapping one replaces `CurrentQueueStore` with the whole result list and starts at the tapped index. Infinite scroll through `vm.loadMore()` when the last row appears. Premieres are hidden when `hideVideoPremieres` is on. | No |

### SearchFilterSheet (`SearchView.swift:357`)
Sheet ID is `search.filterSheet` (literal). Detents are medium and large.
- Four inline pickers: Sort by, Upload date, Type, Duration.
- "Cancel", "Apply" (calls `vm.applyFilter`) and bottom-bar "Reset" (disabled when the draft is default).

Signed-in vs signed-out: no difference.

## Channel
- File: `Views/Channel/ChannelView.swift:10` (body at `:32`, content `:61`).
- Reached: any `.openChannel` notification, pushed on the selected tab's stack as `ChannelDestination`. Sources are:
  - the avatar button or "Go to channel" menu item on a VideoRow,
  - the Watch page channel row (which first minimizes the player),
  - Account > Channels,
  - `--uitesting-deeplink-channel=`.
- It loads in `onAppear`. An error alert "Can't load channel" offers Retry and Dismiss.
- Skeleton and content have the same `channel.view` ID.

| Control | AccessibilityID | Expected behaviour | Signed-in only? |
|---|---|---|---|
| Scroll container | `channel.view` (literal) | Pull-to-refresh calls `vm.load`. Hero banner stretches on overscroll. | No |
| Header | `channel.header` (literal) | Banner, avatar, title (`channel.title`), "handle · subscribers · videos". | No |
| Description button (only if a description exists) | hint "Shows the channel description" | Opens ChannelAboutSheet (medium and large detents, "Done" button, selectable text with links). | No |
| Subscribe pill (`SubscribeButton`, wide) | `channel.followButton` (literal) | See the SubscribeButton section. | No (behaviour differs) |
| More menu (…) | `channel.sponsorBlockButton` (literal), label "More" | Contains "Exclude from SponsorBlock" / "Use SponsorBlock on this channel" and Share. The first toggles `sponsorBlockExcludedChannels`. | No |
| Segmented picker Videos / Playlists | `channel.tabPicker` (literal) | Switches the content. Playlists load lazily with a skeleton. | No |
| Floating tab buttons (bottom-right glass pair; appear after the picker scrolls off screen) | `channel.floatingTabs` (literal), labels "Videos" / "Playlists" | Scrolls back to the picker and selects that tab. | No |
| Videos list | none | Card VideoRows with `showsChannel: false`. Infinite scroll through `vm.loadMore`. "No videos yet" when empty. | No |
| Playlists list | none | Rows push PlaylistView. "No playlists" when empty. Each row shows a video-count badge. | No |

### SubscribeButton (`ChannelView.swift:440`)
Also used in WatchView. ID is `channel.followButton`, and on the Watch page it is overridden to `watch.subscribeButton`.
- Hidden (opacity 0) and disabled until ready. Signed in, "ready" means the account subscription set has loaded.
- Not subscribed: a red "Subscribe" pill. Tap subscribes.
- Subscribed: a "Subscribed" pill that is a Menu with a destructive "Unsubscribe".
- Signed in: `api.subscribe` / `api.unsubscribe`, and the pill only flips on success. A failure is logged and the pill does not change.
- Signed out: it follows or unfollows locally through `LocalSubscriptionStore`, so no account is needed.
- It gives haptic feedback.

## Playlist
- File: `Views/Browse/PlaylistView.swift:9` (body at `:24`).
- Reached from:
  - the feed playlist placeholders,
  - the Channel playlists tab,
  - Account > Liked videos ("LL"),
  - Account > Playlists,
  - the current-queue playlist.
- It loads in `onAppear`. Error alert "Can't load playlist" offers Retry and Dismiss.

| Control | AccessibilityID | Expected behaviour | Signed-in only? |
|---|---|---|---|
| List | `playlistView.feed` (literal) | Pull-to-refresh calls `load(refresh: true)`. Pagination through `loadMoreIfNeeded`. | No |
| Row tap | `video.card.<id>` | Replaces `CurrentQueueStore` with the playlist and starts at `playlistIndex`, then opens the player. | No |
| Row menu | none | Standard VideoRow menu, with `currentPlaylistId` set. Inside "WL" the menu shows "Remove from Watch later". | Partly |
| "Clear queue" trash (toolbar; only when `playlistId == CurrentQueueStore.playlistID`) | label "Clear queue" | Clears the queue and pops the view. | No |
| Empty state | `feed.emptyState` | "No videos" / "This playlist is empty". | No |

### PlaylistPickerSheet (`Views/Browse/PlaylistPickerSheet.swift:10`)
- Reached from "Add to playlist" in the VideoRow menu, and the "Save" chip on the Watch page (copy mode both times). A move mode exists but nothing reaches it from the UI.
- Title "Copy to Playlist" / "Move to Playlist".
- States: loading spinner, "Could Not Load Playlists", "No Playlists", or the list. Rows show title and count.
- Tapping a row calls `addToPlaylist`. In move mode it also removes from the source.
- Dismisses automatically after a pick. Swiping down closes it without saving. Medium and large detents.
- No accessibility IDs. Signed-in only.

## Watch page (full-screen cover)
- File: `Views/Watch/WatchView.swift:12` (`WatchView`, body at `:19`) and `WatchInfoView` at `:68`.
- Reached: any video play. It is presented through `landscapePlayerCover` (`Views/LandscapeFullScreenCover.swift:54-73`) when `playerState.presentation == .fullScreen` (`RootView.swift:118`).
- Layout: PlayerView at 16:9 (the top safe area is filled black) with a scrolling info panel below. In landscape (vertical size class compact) the player fills the screen and the info panel is hidden.
- Page ID is `watch.page`.
- The scroll position resets to the top when the video changes.
- Autoplay is held (`isAutoplayHeld`) while the description or comments sheet is open.

| Control | AccessibilityID | Expected behaviour | Signed-in only? |
|---|---|---|---|
| Title block | `watch.title` (title), `watch.stats` ("views · age"), `watch.description` (the button) | Opens the DescriptionSheet. The title is a single line that does not wrap. | No |
| Channel row button | `watch.channelRow` | Minimizes the player, then opens the channel in the selected tab. Disabled when `channelId` is empty. | No |
| Subscribe pill | `watch.subscribeButton` | See SubscribeButton. | No (behaviour differs) |
| Like chip (shows the RYD count) | label "Like", value = count | `vm.like()`. Filled when the like status is like. | Yes (disabled when signed out) |
| Dislike chip | label "Dislike", value = count | `vm.dislike()`. | Yes (disabled when signed out) |
| Comments chip (hidden for live) | `watch.commentsRow` | Loads and opens CommentsSheet. | No |
| Favorite chip | `watch.favoriteButton` | Toggles the local favorite. Label alternates "Favorite" / "Favorited". | No |
| Share chip | `watch.shareButton` | ShareLink. | No |
| Chapters chip (only if chapters exist; shows the current chapter title) | `watch.chapters` | Opens ChaptersSheet. | No |
| Save chip | `watch.playlistButton` | Opens PlaylistPickerSheet. | Yes |
| Captions menu (only when captions are available) | `player.captionsMenu` | Off plus each track. Auto-generated tracks are marked "(auto)". | No |
| Speed and quality menu | `player.moreButton` (literal), label "Speed and quality" | PlaybackOptionsMenuContent (see below). A tap also prefetches the quality tracks. | No |
| Picture in Picture chip (only if `pipEnabled`, a controller exists and audio only is off) | `player.pipButton` (literal), label "Picture in Picture" | Starts or stops PiP. | No |
| "Up next" header | `watch.upNext` | Heading. | No |
| Autoplay toggle | `watch.autoplayToggle` | Bound to `settings.autoplayEnabled`, the same setting as Settings > "Autoplay next video". | No |
| Up next rows | `video.card.<id>` | `vm.load(video:)`, so the same player instance switches video in place. The first row is highlighted when the video has ended. Skeleton cards with label "Loading" while related videos load. | No |

### Sheets from the Watch page
All three are in `Views/Watch/WatchSheets.swift`, have medium and large detents, and close by swiping down (no Done button).
- **DescriptionSheet** ("Description").
  - Contains title, stats, selectable description text with links, and a Chapters list.
  - Tapping a chapter seeks and closes the sheet.
  - Description timestamps become `smarttube://seek/<s>` links. They seek, and `OpenURLAction` handles them.
- **ChaptersSheet** ("Chapters"). The current chapter is highlighted. Tapping seeks and closes.
- **CommentsSheet** (`watch.commentsSheet`, "Comments"). Contains CommentsListView.

### CommentsListView (`Views/Watch/CommentsListView.swift:8`)
- Empty shows a spinner while loading, otherwise "No comments yet".
- It paginates through a spinner row (`loadMore` runs on `.task`).
- A replies toggle button shows "N replies" or "1 reply" with a chevron. It expands inline and fetches replies on first open.
- "Show more replies" appears while more replies are available.
- Comment text timestamps are `smarttube://seek` links.
- `CommentRowView` is in `Views/Player/PlayerView+AuxViews.swift:13`.
- There are no accessibility IDs on rows or buttons.

Signed-in vs signed-out on this page:
- Like, Dislike and Save chips: Like and Dislike are disabled when signed out. Save is hidden.
- Subscribe uses the local follow path when signed out.
- The in-player More menu hides its Like and Dislike rows when signed out.

## Player (AVPlayer) — PlayerView and controls
- Files:
  - `Views/Player/PlayerView.swift:14` (shell, forces the dark colour scheme),
  - `Views/Player/PlayerView+Lifecycle.swift` (`playerContentView` at about `:56`, lifecycle body at about `:250`),
  - `Views/Player/PlayerView+ControlElements.swift:15` (`PlayerControlsOverlay`),
  - `Views/Player/PlayerView+AVLayer.swift:155` (`PlayerSwipeGestureOverlay`),
  - `Views/Player/PlayerView+AuxViews.swift` (end cards, AirPlay picker).
- Reached: embedded in WatchView.
- Z-order, bottom to top:
  1. black background,
  2. AVPlayerLayer,
  3. thumbnail poster while loading,
  4. audio-only thumbnail overlay,
  5. swipe gesture overlay,
  6. spinner and retry status,
  7. hold-speed badge,
  8. controls overlay,
  9. error banner,
  10. SponsorBlock toast,
  11. caption cues,
  12. end cards,
  13. autoplay countdown.
- Toasts (seek, `vm.toastMessage`) show for 2 s.

### Gestures (`PlayerSwipeGestureOverlay`, active only while `!isScrubbing && !controlsVisible`)

| Gesture | Expected behaviour |
|---|---|
| Single tap | Toggles controls. Suppressed while end cards are visible. |
| Double tap, left third | Seek back `seekBackSeconds`. Toast "← Ns". |
| Double tap, right third | Seek forward `seekForwardSeconds`. Toast "Ns →". |
| Double tap, middle third | Nothing. Fit / Fill is "Fill screen" in the full screen More menu. |
| Horizontal swipe left (>40pt) | `playNext` with a slide transition. It snaps back if there is no next video. |
| Horizontal swipe right | `playPrevious`, with the same behaviour. |
| Pull down | Full screen: leaves full screen on release. Watch page: the player follows the finger and shrinks towards the mini player while the page fades. Released past 35% of the way, or with a flick, it minimizes (or stops when `miniPlayerEnabled` is false); otherwise it goes back. Works with the controls up too. |
| Long press (0.4 s) | Hold-to-speed (2x) with a badge. Releasing ends it. |
| Swipe left or right while the controls are up (a `simultaneousGesture` drag, minimum 50pt) | Same results as above. |

There is no brightness or volume drag on the AVPlayer path. Those exist only on the TOS player.

### Controls overlay (`PlayerControlsOverlay`, `:15`)
- A tap on the scrim toggles the controls. A double tap on the scrim seeks, as above.
- Controls auto-hide after `controlsHideTimeout`, which is 1.5x longer in landscape.

| Control | AccessibilityID | Expected behaviour | Signed-in only? |
|---|---|---|---|
| Title (invisible, for automation) | `player.titleLabel` (literal) | Holds the current title. The video ID is the placeholder in `--uitesting` mode. | No |
| AirPlay route picker | `player.airPlayButton` (literal), label "AirPlay" | System route picker. | No |
| Full-screen toggle | `player.landscapeLockButton` (literal), labels "Full screen" / "Exit full screen" | Toggles `OrientationManager.isFullScreen`, which also follows turning the phone. | No |
| Captions menu (fullscreen top bar, only if captions exist) | `player.captionsMenu` | Same as the Watch-page chip. | No |
| More menu (fullscreen top bar) | `player.moreButton`, label "More" | Like and Dislike rows (`player.moreMenu.likeRow` / `.dislikeRow`, literal) when signed in, then PlaybackOptionsMenuContent, then "Fill screen" (`player.moreMenu.fillScreenRow`, hidden in audio-only mode). The controls stay up while the menu is open, for up to 30 s. | Partly (Like and Dislike) |
| Previous video (hidden for live) | `player.previousVideoButton` (literal), label "Previous video" | `vm.playPrevious`. Disabled when `hasPrevious` is false. | No |
| Play / Pause / Replay | `player.playPauseButton` (literal), label "Play" / "Pause" / "Replay" | `togglePlayPause`. VoiceOver custom actions "Back N seconds" and "Forward N seconds". | No |
| Next video | `player.nextVideoButton` (literal), label "Next video" | `vm.playNext`. Disabled when `hasNext` is false. | No |
| Progress bar | `player.progressBar` (literal) | Drag to scrub. The scrub-time label (with the chapter title) replaces the transport row while scrubbing. SponsorBlock segment markers are coloured. Chapter dots are tappable and seek. | No |
| Current time / duration labels | `player.currentTimeLabel` / `player.durationLabel` (literal) | VOD only. | No |
| Live button (live streams only) | `player.liveButton` | Go to live edge. Label "Live" when at the edge, otherwise "Go to live". For live, "-hh:mm" is shown when behind the edge. | No |
| Transport buttons while loading | none | The whole transport row is disabled and at 30% opacity while `isLoading`. | No |

### Playback options menu (`Views/Player/PlaybackOptionsMenu.swift`, shared)
- **Speed** submenu, from `AppSettings.availableSpeeds`, "Normal" for 1.0.
- **Quality** submenu: Auto plus the available formats. Choosing one shows a toast "<quality> · may take up to 30s". Hidden in audio-only mode or when there are no formats.
- **Audio track** submenu (only when more than 1 track).
- **Sleep timer** submenu: Off, and `PlaybackViewModel.sleepTimerOptions` in minutes.
- **Audio only** toggle, `player.moreMenu.audioOnlyRow` (literal). Shows the thumbnail overlay `player.audioOnlyOverlay` ("Audio only — thumbnail").

### Other overlays
- **Error banner** (`PlayerView+ControlElements.swift:453`).
  - ID is `player.errorBanner`, or `player.ipBlockBanner` for IP-block errors.
  - "Try again" is `player.retryButton`. It is hidden for IP-block and sign-in-required errors.
  - A "Sign in" button (`player.signInButton`) appears on sign-in-required errors and opens SignInView.
- **SponsorBlock skip toast**: a "Skip <category>" button at the right edge. It shows when the category action is "Show button".
- **Caption cues**: shown above the controls (80pt) or near the bottom.
- **End cards** (`EndCardOverlay`): label "End card: <title>". Tapping loads that video. Shown regardless of controls.
- **AutoplayCountdownOverlay** (`Views/Player/AutoplayCountdownOverlay.swift:9`), ID `player.autoplayCountdown` (`AccessibilityID.Player.autoplayCountdown`).
  - Text is "Up next in N", or "Waiting while you read" when `isAutoplayHeld`. It shows the next title unless shuffle or the queue is active.
  - Buttons: "Cancel" (`cancelAutoplayCountdown`) and "Play next video now" (`playNextNow`, with a progress ring).
  - It runs for `autoplayDelay` seconds. The setting "Don't wait" makes it start immediately.
- **PiP**: set up when `pipEnabled` and the platform supports it, or `--uitesting-enable-pip` is passed. Starts from the Watch chip. It is handled automatically on backgrounding. Audio only never uses PiP: leaving the app just keeps the sound playing. Background audio follows `backgroundPlaybackEnabled`.

## Mini player (AVPlayer)
- File: `Views/Player/MiniPlayerView.swift`, resting places and release rule in `MiniPlayerLayout.swift`. It is overlaid on `MainTabView` and only visible while `PlayerStateStore.isVideoFloating` (minimized and not audio only).
- Reached: pulling the player down, VoiceOver's two-finger scrub, dismissing the cover, or opening a channel from the Watch page. There is no minimize button.
- Window: draggable and pinch-resizable, width 160-340 (default 220), 16:9, with a thin red progress bar. State persists in `@AppStorage("miniPlayer.width")` and `("miniPlayer.corner")`.
- ID `miniPlayer.bar` (literal). VoiceOver label is the video title, hint "Opens the video".

| Control | AccessibilityID | Expected behaviour | Signed-in only? |
|---|---|---|---|
| Tap (drag with <10pt movement) | `miniPlayer.bar` | `playerState.expand()`: the window grows back into the Watch page. | No |
| Drag and release | none | Follows the finger and stays where it is dropped, moved back just enough to be fully on the screen and above the tab bar. A flick glides on a little; it does not close. Minimizing from the Watch page always starts in a bottom corner, on the side the window was last left. | No |
| Drag off the screen, or throw it at the side edge it overlaps | none | More than half of the window off the screen, or a throw above 1200 pt/s: slides away and calls `stop()`. | No |
| Pinch (Magnify) | none | Resizes within 160-340, persisted. | No |
| VoiceOver "Close" action | none | `stop()`. | No |

There is no on-screen close or play button on the AVPlayer mini player. Playback continues while it is minimized, and the foreground and background scene hooks keep it correct (`AppEntry.swift:158-165`).

## Audio-only mini player (tab-bar bottom accessory)
- File: `Views/Player/MiniPlayerBar.swift`. Shown by `MiniPlayerAccessory` while `PlayerStateStore.isAudioDocked` (minimized and audio only). The TOS mini player uses the same bar.
- Bar ID `audioPlayer.miniPlayerBar`. Artwork, title and channel; while the tab bar is minimized only the title and Play / Pause fit.

| Control | AccessibilityID | Expected behaviour | Signed-in only? |
|---|---|---|---|
| Artwork and title button | `audioPlayer.miniPlayer.expandButton` | `playerState.expand()`. | No |
| Play / Pause | `audioPlayer.miniPlayer.playPauseButton` | Pauses or resumes. | No |
| Close (xmark) | `audioPlayer.miniPlayer.closeButton` | `playerState.stop()`. | No |

## TOS mini player (tab-bar bottom accessory)
- File: `Views/Player/TOSMiniPlayerView.swift:11`. It is shown by `MiniPlayerAccessory` (`RootView.swift:182`) only while `tosState.presentation == .miniPlayer`.
- Bar ID `tosPlayer.miniPlayerBar`.
- The accessory is an empty capsule on iOS 26.0 while nothing plays. 26.1 hides it.

| Control | AccessibilityID | Expected behaviour | Signed-in only? |
|---|---|---|---|
| Thumbnail and title button | `tosPlayer.miniPlayer.expandButton` | `tosState.expand()`. | No |
| Play / Pause | `tosPlayer.miniPlayer.playPauseButton` | Pauses or resumes the web player. | No |
| Close (xmark) | `tosPlayer.miniPlayer.closeButton` | `tosState.stop()`. | No |

## TOS player (last-resort WKWebView)
- File: `Views/Player/TOSPlayerView.swift:38`. Reached only through `PlayerRouter.open` when `fallbackVideoId == video.id`, or by launch args. It is presented with the same `landscapePlayerCover` (`RootView.swift:125`).
- State label (invisible): `tosPlayer.stateLabel`.
- Fatal embed errors show an error screen ("YouTube won't play this video in the app.") and do not fall back to AVPlayer.

| Control | AccessibilityID | Expected behaviour | Signed-in only? |
|---|---|---|---|
| Swipe down in the middle 60% of the screen | none | Leaves full screen, otherwise `tosState.minimize()`. There is no minimize button. | No |
| Speed menu | `tosPlayer.speedButton`, label "Playback speed" | Pick a speed. | No |
| More menu | `tosPlayer.moreButton`, label "More" | Rows listed below. | Partly |
| Full screen | `tosPlayer.landscapeLockButton` | Toggles `OrientationManager.isFullScreen`. | No |
| Seek back N s | `tosPlayer.seekBackButton` | Seeks back. | No |
| Previous | `tosPlayer.previousButton` | Previous video. Disabled when none. | No |
| Next | `tosPlayer.nextButton` | Next video. Disabled when none. | No |
| Seek forward N s | `tosPlayer.seekForwardButton` | Seeks forward. | No |
| More: Like / Dislike | `tosPlayer.moreMenu.likeRow` / `.dislikeRow` | Like or dislike. | Yes |
| More: Sleep timer | `tosPlayer.moreMenu.sleepTimerRow` | Submenu: Off, N minutes. | No |
| More: Share | `tosPlayer.moreMenu.shareRow` | ShareLink. | No |
| More: Comments | `tosPlayer.moreMenu.commentsRow` | Opens CommentsSheet, as on the Watch page. | No |
| More: Chapters (only when chapters exist) | `tosPlayer.moreMenu.chaptersRow` | Opens ChaptersSheet, without a highlighted current chapter. Tapping seeks and closes. | No |
| More: Loop | `tosPlayer.moreMenu.loopRow` | Toggles looping. | No |
| SponsorBlock skip toast | `tosPlayer.skipToast` | A "Skip <label>" button, plus the report button `tosPlayer.reportSegmentButton` (label "Report Incorrect Segment"). | No |
| Auto-skip undo toast | `tosPlayer.undoAutoSkipToast` | Undo, plus the report button. | No |
| Swipe left / right (top region only) | none | Next / previous video. | No |
| Vertical drag, left edge 20% / right edge 20% (top region) | none | Adjusts brightness (left) or system volume (right), with `GestureAdjustmentHUD`. | No |
| Edge swipe right from the left 24pt | none | `tosState.stop()` (ends playback). | No |

Signed-in only: the Like and Dislike rows in the More menu.

## Full-screen presenter (`Views/LandscapeFullScreenCover.swift`)
- `landscapePlayerCover` is a UIKit `UIViewControllerRepresentable` (`LandscapePresenter`, `:73`) that presents a `LandscapeAwareHostingController` from the window root.
- Supported orientations are `.landscape` while `OrientationManager.shared.isFullScreen`, and `.portrait` otherwise. The status bar is light.
- It re-injects the environment (settings, auth, player stores, router, API) into the hosted content.
- It dedupes by item ID, and defers presentation while a transition is in flight.
- `AppDelegate` returns the same mask (`SmartTubeApp/Sources/AppDelegate.swift`).
- Test points: rotate to landscape (fullscreen player), rotate back, dismiss (swipe down), and the presenter not resurrecting the mini player after `stop()`.

## Settings
- File: `Views/Settings/SettingsView.swift:9`. A `Form` with the nav title "Settings" and the tab bar hidden.
- Reached: Account tab > gear (`account.settingsButton`).
- Pushed pages hide the tab bar too.

| Control | AccessibilityID | Expected behaviour | Signed-in only? |
|---|---|---|---|
| Accounts row (shows the account name) | `settings.accountsLink` | Pushes AccountSwitcherView. | Yes |
| "Sign in" button | `settings.signInButton` (literal) | Opens SignInView. | Signed-out only |
| Quality on Wi-Fi picker (Auto / each `VideoQuality`) | `settings.qualityPicker` (literal) | Sets `preferredQuality`. | No |
| Quality on cellular picker | `settings.cellularQualityPicker` (literal) | Sets `cellularQuality`. | No |
| "Autoplay next video" toggle | none | `autoplayEnabled`. Same value as `watch.autoplayToggle`. | No |
| "Wait before next video" picker (shown only when autoplay is on; "Don't wait", 3, 5, 10, 15 seconds) | `settings.autoplayDelayPicker` (literal) | `autoplayDelay`. | No |
| "Background play" toggle | none | `backgroundPlaybackEnabled`. | No |
| "Picture in Picture" toggle | none | `pipEnabled`. Controls the Watch-page PiP chip. | No |
| "Save watch history" toggle | none | `historyState`. `AppEntry` mirrors it into `browseViewModel` history. | No |
| "Clear watch history" (destructive; disabled when empty) | `settings.clearLocalHistoryButton` (literal) | `LocalWatchHistoryStore.clear()`. | No |
| SponsorBlock toggle | `settings.sponsorBlockToggle` (literal) | `sponsorBlockEnabled`. | No |
| One picker per SponsorBlock category (shown when on; Skip, Show button, Nothing) | `settings.sponsorBlock.<category rawValue>` (literal) | Per-category action. | No |
| "Shortest segment" picker (Off, 1, 2, 5, 10 s) | none | `sponsorBlockMinSegmentDuration`. | No |
| "Excluded channels (N)" link | `settings.sponsorBlockExcludedChannels` (literal) | Pushes `SponsorBlockExcludedChannelsView` (`:197`): a list of channel titles. Swipe-delete and an Edit button remove them. Empty text: "Exclude a channel from its page's More menu". | No |
| DeArrow toggle | none | `deArrowEnabled`. Replaces titles and thumbnails. | No |
| "Playback diagnostics" link | `settings.diagnosticsLink` | Pushes PlaybackDiagnosticsView. | No |
| Version row | none | "<short> (<build>)". | No |

Settings that are in `AppSettings` but have no control in this iPhone UI: `miniPlayerEnabled`, `seekBackSeconds`, `seekForwardSeconds`, `controlsHideTimeout`, `loopEnabled`, `shuffleEnabled`, `landscapeAlwaysPlay`, `hideVideoPremieres`, `highResThumbnails`, `perDeviceRecommendationsEnabled`, `preferH264`, `useTOSPlayerOnMac`, `audioOnlyMode` (reachable only through the player menu), `poTokenServiceURL`. Tests must change them through launch args or by pre-seeding stored settings.

### Playback diagnostics (`Views/Settings/PlaybackDiagnosticsView.swift:5`)
- "Client config" shows Version and Source order.
- A "Refresh client config" button forces a refresh and shows "Refreshing…" while busy.
- A "Sources (last N attempts)" list shows each source's success rate, average seconds and attempt count. "No loads recorded yet" when empty.

## Signed-in vs signed-out summary

| Area | Signed out | Signed in |
|---|---|---|
| Featured | Topic-channel mix | YouTube home, finite |
| Subscriptions | Local follows feed | Account feed |
| Account tab | Sign-in header plus History, Favorites, Channels | Avatar header plus Watch later, Liked videos, Playlists as well |
| Toolbar avatar | Person icon opens SignInView | Avatar opens the account switcher |
| Subscribe | Local follow and unfollow | API subscribe and unsubscribe |
| Watch chips | Like and Dislike disabled, Save hidden | All enabled |
| VideoRow menu | Favorite, Share, Go to channel only | Adds Save to Watch later (or Remove), Add to playlist |
| Settings | "Sign in" | "Accounts" link |
| Player More menu | No Like or Dislike rows | Like and Dislike rows |
| Channels list | Local follows | Account subscriptions |
| History | On-device only | On-device (plus whatever the signed-in feed returns) |

## Launch arguments
Launch args are read directly from `ProcessInfo.processInfo.arguments`. All are test-only. Several take effect on cold start and some only once per launch (flags noted below).

| Argument | Where | Effect |
|---|---|---|
| `--uitesting` | `RootView.swift:138`, `AppEntry.swift:192,331` | Enables UI-test affordances: the invisible re-open button `uitesting.reopenDeeplinkVideoButton` (see below), the video ID used as a placeholder title for deep-linked videos, and direct `deepLinkedVideo` assignment for `--uitesting-deeplink-video=`. |
| `--uitesting-tab=<featured\|popular\|subscriptions\|account\|search>` | `RootView.swift:26` | Starts on that tab. An unknown value falls back to Featured. |
| `--uitesting-reset-settings` | `Services/SettingsStore.swift:32` | Resets `AppSettings` to defaults, discarding stored settings. |
| `--uitesting-disable-sponsorblock` | `SettingsStore.swift:35` | Sets `sponsorBlockEnabled = false`. |
| `--uitesting-audio-only-mode` | `SettingsStore.swift:38` | Sets `audioOnlyMode = true`. |
| `--uitesting-signed-in` | `Services/AuthService.swift:108` | Forces `isSignedIn = true` without credentials (no access token, so API calls stay anonymous). |
| `--uitesting-sign-out` | `AppEntry.swift:102` | Clears the in-memory session on appear. The keychain is preserved, so the next cold start is signed in again. |
| `--uitesting-trigger-sign-in` | `AuthService.swift:127` | Wipes all auth state (in-memory, keychain, cookies) and starts the device-code flow immediately. |
| `--uitesting-deeplink-video=<id>` | `AppEntry.swift:312`, `RootView.swift:138` | Once per launch. Waits up to 5 s for a token refresh if signed in without a token. In `--uitesting` mode it sets `deepLinkedVideo` after 0.5 s with the ID as title. Otherwise it opens `smarttube://video/<id>`. The invisible `uitesting.reopenDeeplinkVideoButton` (44x44, bottom-leading) re-opens the same video after `stop()`, but only while both players are hidden. |
| `--uitesting-pending-video=<id>` | `AppEntry.swift:387` | Once per launch. Simulates the Share Extension's App Group `pendingVideoID` path. |
| `--uitesting-deeplink-channel=<channelId>` | `AppEntry.swift:404` | Once per launch. Posts `.openChannel`, so the selected tab pushes ChannelView. |
| `--uitesting-inject-queue-video-ids=<id1,id2,...>` | `AppEntry.swift:354` | Once per launch. Fills `CurrentQueueStore` with those videos (ID as title) and opens the first through the deep-link path. Used for queue auto-advance and prefetch tests. |
| `--uitesting-inject-related-video-ids=<ids>` | `ViewModels/PlaybackViewModel+Loading.swift:179,1293` | Synchronously sets `relatedVideos` (title = ID, channel "Test Channel") and `hasNext = true` before the first load frame. Makes Next and Up next testable offline. |
| `--uitesting-inject-sponsor-segments=<start-end:category,...>` | `Views/Player/TOSPlayerViewModel+SponsorBlock.swift:65` | TOS player only. Injects fake segments, e.g. `2-6:sponsor`. Categories are the `SponsorSegment.Category` raw values. |
| `--uitesting-inject-recommended-ids=<ids>` | `SmartTubeIOSCore/BrowseViewModel.swift:208` | Legacy. Only acts on a `.recommended` section, which none of the five iPhone tabs uses. Likely a no-op. |
| `--uitesting-show-controls` | `PlayerView+Lifecycle.swift:344`, `PlaybackViewModel+ControlsVisibility.swift:37`, `PlaybackViewModel+Loading.swift:196` | Shows the player controls on appear and keeps them from auto-hiding. |
| `--uitesting-enable-pip` | `PlayerView+Lifecycle.swift:386` | Sets up PiP even when `isPictureInPictureSupported()` is false (simulator). |
| `--uitesting-disable-prefetch` | `SmartTubeIOSCore/DebugFlags.swift:22` | Disables the in-memory caches and prefetch (`DebugFlags.cachingDisabled`), for cold-path tests. |
| `--uitesting-extended-fetch-timeout` | `BrowseViewModel.swift:344` | Raises the browse fetch timeout from 20 s to 60 s. |
| `--uitesting-force-stream-method=<method>` | `AppEntry.swift:84`, `ViewModels/StreamMethodProbeSupport.swift`, `PlaybackViewModel+Fallback.swift:87` | Restricts stream fetching to one named client, and skips the preload. The player then exposes `player.probeStreamResult` (invisible text with the stream type and max resolution). |
| `--uitesting-botguard-probe=<videoId>` | `AppEntry.swift:422` | Runs the BotGuard pipeline in the background. It writes the result to `bg_probe_result.txt` in Documents (`STARTED`, then `SUCCESS` or `FAILED`) and logs. |
| `--uitesting-inline-tos` | `TOSPlayerViewModel.swift:423` | Shortens the TOS iframe start delay (0.3 s instead of 1.5 s). The inline presentation it names is no longer in `RootView`, so only the delay still applies. |
| `--uitesting-simulate-signin-required` | `TOSPlayerViewModel+WebBridge.swift:51` | TOS player. Sets `playerError = .signInRequired` on "ready", to test the sign-in banner. |

Other launch-time inputs (not launch args):
- App Group `group.com.void.unctube` keys read on every `.active` transition (`AppEntry.swift:36-40,145-157`): `pendingVideoID` (plays the video), `pendingWatchLaterVideoID` (saves to Watch Later, alert if signed out), `pendingQueueVideoID` (appends to the queue), `pendingRSSFeedURL` (adds an RSS feed).

## Deep links
Registered scheme: `smarttube` (`SmartTubeApp/SmartTubeApp/Info.plist`, `CFBundleURLTypes`, name `com.void.smarttube.oauth`). The app handles it through `.onOpenURL` (`AppEntry.swift:144,183`).

### `smarttube://` (`SmartTubeIOSCore/SmartTubeURLScheme.swift`)
- `smarttube://video/<ID>` plays that video (the first path component is the ID).
- `smarttube://watch?v=<ID>` plays that video.
- Scheme and host matching are case-insensitive. Any other host, or an empty ID, is ignored silently.
- No ID-format validation is done here. Any non-empty string is accepted, and an invalid one fails at load.
- Behaviour:
  - Normally it sets `browseVM.deepLinkedVideo`, and `MainTabView` calls `playerRouter.open`.
  - If a full-screen player (AVPlayer or TOS) is already up, it calls `playerRouter.open` directly. UIKit has paused the underlying SwiftUI view in that state.
  - It clears the pending App Group `pendingVideoID` key so the video is not replayed.
- `smarttube://seek/<seconds>` is a different internal link. Description and comment timestamps use it, and the Watch page's `OpenURLAction` turns it into a seek. It is not handled by `onOpenURL`.
- There is no deep link for channels or playlists, apart from the test-only `--uitesting-deeplink-channel=`.

### `YouTubeLinkHandler` (`SmartTubeIOSCore/YouTubeLinkHandler.swift`)
It returns an 11-character video ID (URL-safe base64 alphabet only) or nil. It is used by `URLVideoResolver`, which `SmartTubeApp/ShareExtension/ShareViewController.swift:481` calls. The main app target does not register YouTube URLs or universal links itself (no `applinks` or YouTube schemes in the plist), so these formats are handled via the Share Extension path, not via `onOpenURL`.
- `https://www.youtube.com/watch?v=ID` (also `youtube.com`, `m.youtube.com`, `music.youtube.com`, `http`)
- `https://youtu.be/ID`
- `https://www.youtube.com/shorts/ID`
- `https://www.youtube.com/v/ID`
- `youtube://watch?v=ID`
- `youtube://ID`
- `vnd.youtube://ID`
- `vnd.youtube:ID`

Negative cases: a wrong host, an ID that is not exactly 11 characters, or an unsupported path return nil.

## End-to-end flows

1. **Search to watch to minimize to switch tab to restore.**
   - Search tab: type a query, press Return, tap a result.
   - Watch page opens; confirm `watch.page` and `player.titleLabel`.
   - Pull the player down; it shrinks into the mini player in a bottom corner and audio continues.
   - Switch to Account, then Featured; the mini player stays and keeps playing.
   - Tap `miniPlayer.bar` to restore.
   - Check position continuity and that controls and the Watch page layout are intact.
2. **Mini player gestures.** Drag it anywhere and check it stays there; reopen it, minimize again and check it starts at the bottom. Pinch to resize and relaunch to check the size persists. Flick it across the screen and check it stays. Drag it off the screen and check playback stops and nothing resurrects. Repeat the minimize with Audio only on: the bar docks to the tab bar.
3. **Sign in to subscriptions to channel to subscribe and unsubscribe.**
   - Account > Sign in, tap "Open sign-in page", complete the Google device-code flow.
   - Sheet auto-dismisses; check the Account header shows the avatar.
   - Subscriptions tab loads the account feed.
   - Open a channel from a row's avatar; subscribe, then unsubscribe through the menu.
   - Check the pill state, and that Subscriptions reflects it after a refresh.
4. **Signed-out local follow.** Signed out, open a channel, tap Subscribe, and see the channel in Account > Channels and its videos in Subscriptions. Unfollow and check it disappears.
5. **Watch to Up next to autoplay.**
   - Play a video; scroll the info panel to Up next.
   - Verify the `watch.autoplayToggle` is on.
   - Let the video end: `player.autoplayCountdown` appears ("Up next in N").
   - Test Cancel, then the same again with "Play next video now".
   - Test a full countdown (it should advance by itself).
   - Open the description or comments during the countdown (the label should switch to "Waiting while you read").
   - Set "Wait before next video" to "Don't wait" and repeat.
   - Turn the toggle off and check that nothing auto-plays.
6. **Queue playback.** Play from a search or playlist (which replaces the queue). Use Next and Previous (buttons and swipes) to move through it. From a playlist, "Clear queue" empties it. Use `--uitesting-inject-queue-video-ids` for an offline version.
7. **Account switching.** With two accounts, switch from the avatar sheet and check the app jumps to Featured and feeds reload with the new token. Add an account. Swipe-delete the non-active account. Sign out of the active one and check the UI falls back to signed-out.
8. **Player controls.** Show the controls, seek on the progress bar and release, tap a chapter dot, and check speed, quality (including the toast), sleep timer, captions and audio-only. Toggle full screen with the button and by rotating; the button must match each time. Test double-tap seek, "Fill screen" in the full screen More menu, and long-press 2x. Verify controls auto-hide (1.5x in landscape).
9. **Live stream.** Open a live video: no previous button, the Live button shows behind-live time, and "Go to live" returns to the edge.
10. **Comments.** Open the sheet from the Watch page, scroll to paginate, expand and collapse replies, "Show more replies", and tap a timestamp, which seeks (`smarttube://seek`).
11. **SponsorBlock.** Use `--uitesting-inject-sponsor-segments` on the TOS path, or real segments. Check Skip, "Show button" and Nothing per category, plus the channel exclusion from the channel More menu and the Settings list.
12. **Deep link.** Cold launch with `smarttube://video/<ID>` and `smarttube://watch?v=<ID>`. Also open one while a video is already full screen, and open one while the mini player is showing. Use `--uitesting-deeplink-video=<ID>` and `uitesting.reopenDeeplinkVideoButton` to check a re-open after `stop()` plays again.
13. **Share Extension hand-off.** Share a YouTube link and check the video plays on foreground (`pendingVideoID`). Check "Watch Later" signed in versus the "Sign In Required" alert when signed out. Check `pendingQueueVideoID` appends to the queue.
14. **Fallback to TOS.** When AVPlayer exhausts its streams for a video, the router stops AVPlayer and opens the TOS player. Check the TOS mini bar, controls and that fatal errors stay on the TOS error screen. Use `--uitesting-simulate-signin-required` to see the sign-in banner.
15. **Search filters.** Apply sort, date, type and duration filters, check the chips and the re-search, remove one chip, and Reset. Check recent history entries, removal and Clear.
16. **Popular paging.** Swipe through Music, Gaming, Live and Sports and back, with a partial drag (snap back) and a fling. Check the title cross-fade and that vertical scrolling still works.
17. **Feeds.** Pull-to-refresh and infinite scroll on Featured, Popular and Subscriptions. Test an offline state ("Can't load videos"). Test the empty Subscriptions state and its "Find channels" button jumping to Search.
18. **Library.** History, Watch later (Remove from Watch later through the menu), Liked videos, Playlists, Favorites (swipe-delete), Channels.
19. **Settings round trip.** Change the Wi-Fi and cellular quality and autoplay delay, toggle history, background play and PiP. Clear watch history, toggle DeArrow and crash reports, open diagnostics and refresh. Relaunch and check the values persist. Check `--uitesting-reset-settings` restores defaults.
20. **Orientation and PiP.** Rotate the Watch page between portrait and landscape (info panel hides, status bar hides). Start PiP from the chip, then background the app and return. Check background audio on and off.
21. **Accessibility.** VoiceOver on the video card (one stop per row), the mini player's "Close" action, the play button's seek actions, and the Dynamic Type layout of the Watch chips.
22. **Tab behaviour.** Scroll down on a feed (tab bar minimizes), switch tabs and check each tab's stack keeps its place. Open a channel from a Watch page in the selected tab, and from the mini player's Watch page, after switching tabs.