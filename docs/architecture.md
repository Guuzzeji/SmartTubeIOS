# Architecture

What the code does today, by area. Each area lists its files, how it works, and its traps: things that broke
once and are not obvious from the code. Terms are in [CONTEXT.md](CONTEXT.md), decisions in [adr/](adr/README.md).
Paths without a folder are under `SmartTubeIOS/Sources/SmartTubeIOS/`; "Core" is `SmartTubeIOS/Sources/SmartTubeIOSCore/`.

## Map

```mermaid
graph TD
    App["iPhone app<br/>SmartTubeApp/Sources"] --> UI["SmartTubeIOS<br/>views, view models, services"]
    Share["Share extension"] --> Core["SmartTubeIOSCore<br/>models, InnerTube API, stores"]
    UI --> Core
    Core --> InnerTube["InnerTube<br/>youtubei.googleapis.com, www.youtube.com"]
    Core --> Sponsor["SponsorBlock, DeArrow"]
    Core --> Config["Remote ClientConfig<br/>config/client-config.json"]
    UI --> Web["WKWebView YouTube pages<br/>TOS player, BotGuard, HLS extraction"]
```

The app and the extension depend on the package, never the other way round. Core must not import `SmartTubeIOS`
or a UI framework; nothing enforces this.

| Looking for | Start at |
|---|---|
| Launch, dependency wiring, deep links | `SmartTubeApp/Sources/AppEntry.swift` |
| Tabs, navigation, the docked player bar | `Views/RootView.swift` |
| A video in any list | `Views/Common/VideoRow.swift` |
| Spacing, buttons and empty states shared by screens | `Views/ViewHelpers.swift` |
| InnerTube requests, by topic | Core `InnerTubeAPI+*.swift`; clients and versions in `InnerTubeClients.swift` |
| Turning JSON into videos | Core `InnerTubeAPI+VideoRenderers.swift` |
| Settings | Core `AppSettings.swift`, `Services/SettingsStore.swift`, `Views/Settings/SettingsView.swift` |
| Sign-in and accounts | `Services/AuthService*.swift` |
| Tests | `SmartTubeIOS/Tests/`, `SmartTubeApp/UITests/`, `scripts/qa/driver/` |

## Navigation

`RootView` is a `TabView` with five tabs, each with its own `NavigationStack`. Every list uses `VideoRow`, and a tap
goes through `PlayerRouter`. Channels and playlists push onto the selected tab's stack (`.openChannel`). The watch
page (`WatchView`) is a full-screen cover. Settings is behind the Account tab's gear.

**Deep links:** the `smarttube://` scheme and the Share extension (through the App Group) set
`browseViewModel.deepLinkedVideo`, which `RootView` opens through `PlayerRouter`. There are no Siri Shortcuts.

**Traps**
- 2026-10-08: while the watch page is up, UIKit pauses the main view's updates, so `onChange(of: deepLinkedVideo)` does not run. `AppEntry.openVideo` calls `PlayerRouter` directly in that case.
- 2026-12-24: opening a second video over an open watch page used to suspend the new one, because the old cover's `onDisappear` ran after the new load began (QA-037).

## Playback

Files: `PlayerRouter.swift`, `ViewModels/PlaybackViewModel*.swift`, Core `StreamSource.swift`, `Services/YouTubeWebViewHLSExtractor.swift`, `Services/BotGuardWebViewRunner.swift`. Stream facts: [research/playing-methods.md](research/playing-methods.md).

1. A tap reaches `PlayerRouter.open`. It opens AVPlayer (`PlayerStateStore`, then `PlaybackViewModel.load`) unless `PlayerStateStore.fallbackVideoId` marks the video as out of streams.
2. **Pipeline (ADR-0005):** `loadAsync` runs `ResolutionPipeline` over an ordered list of `StreamSource`s (visionos, mweb, websafari, tvembedded, webview-hls) within a time budget. `ClientConfig` sets the order, versions and budget; the last winner goes first. `StreamSourceStats` feeds Settings → Playback diagnostics.
3. **Legacy tail:** if the pipeline fails, `exhaustiveRetry` (`PlaybackViewModel+Fallback.swift`) tries a long hand-written cascade. Do not add to it. Its race between three paths is in `+StreamRace.swift`, loading one stream into the player in `+StreamAttempts.swift`, and the web player's manifest in `+WebViewHLS.swift`. The racing paths share one player: change it only inside `withPlayer`, which waits for the `PlayerSlot` (Core).
4. **TOS fallback:** when that gives up too, `onStreamsExhausted` makes `PlayerRouter` open the video in `TOSPlayerViewModel`, YouTube's embed in a WKWebView. Its fatal errors show an error and never bounce back.

**Quality:** `NetworkCostMonitor` tells `PlaybackViewModel` when the network is costly, and `PlaybackQualityManager` caps quality at the cellular setting. HLS follows at once; direct MP4 and composition streams follow from the next load.

**PoToken:** `AppEntry` passes `BotGuardClient` to the API, or `ServerPoTokenProvider` when a service address is set. `BotGuardWebViewRunner` mints tokens in a web view for `websafari` and the legacy tail.

**End of a video** (`handlePlaybackEnd`): loop, else an optional countdown, else `advanceAfterEnd`. That picks the next queue item, then a shuffled or the first related video, or shows the ended state.

**Two players:** AVPlayer and TOS each wire SponsorBlock, watch history and Now Playing on their own. A change to one usually needs the other.

**Traps**
- 2026-12-28: a pause from the PiP window or lock screen looked like a stall, so playback restarted. Stall recovery checks AVPlayer's rate-change reason (`5a84a5c`).
- 2026-05: adaptive URLs with `rqh=1` return 403 on media segments, even when the playlist returns 200, unless they carry a PoToken. Skip them.

## Full screen

Files: `OrientationManager.swift`, `Views/LandscapeFullScreenCover.swift`, `Views/Player/PlayerView+Lifecycle.swift`.

`OrientationManager.shared.isFullScreen` is the only full screen state. The button, a swipe down and turning the phone
change it; both players, the controls and UIKit's orientation mask read it. It is a singleton because UIKit asks for the
mask outside SwiftUI; other state stays in stores injected from `AppEntry` (ADR-0004). `PlayerStateStore.presentation`
only says whether the watch page is open.

**Traps**
- 2026-12-31: the state once lived in four places, so turning the phone left the button wrong. Do not add a second copy (`4574ddd`).
- 2026-12-31: full screen follows *turns* of the phone, not its position. Otherwise the button fights the sensor.
- 2026-12-31: hiding the controls removes the options button, which closes its open menu. An open menu holds the controls, and menus are their own views so playback ticks do not rebuild them (`c2914a3`).
- 2026-05-15: iOS 26 calls the `requestGeometryUpdate` error handler on a background queue. It must live outside any `@MainActor` type, or the app crashes.

## Mini player

Files: `Views/Player/MiniPlayerView.swift`, `MiniPlayerLayout.swift`, `MiniPlayerBar.swift`, `TOSMiniPlayerView.swift`, `PlayerStateStore.swift`.

Pulling the watch page's player down shrinks it, under the finger, into the floating `MiniPlayerView`. `MiniPlayerLayout`
holds the bottom corner both share and decides what a release does: stay, close or count as a tap.
`PlayerStateStore.miniPlayerOrigin` is where the user put the window. Audio only and the TOS fallback dock to the tab bar
instead (`MiniPlayerBar` in `.tabViewBottomAccessory`).

Background audio and PiP belong to AVPlayer. The PiP controller lives in `PlayerStateStore`, bound to a layer that
outlives the watch page, so PiP also starts from the mini player. Audio only never uses PiP.

**Traps**
- 2026-12-31: the window stays where it is dropped. Reopening the watch page must start from `miniPlayerOrigin`, not from the corner (`d21d389`).
- 2026-12-31: minimizing flashed black for a frame, because UIKit removes the watch page's cover a commit after the window takes the shared player view. `MiniPlayerView` hides the cover as it takes the view (`3d38132`).

## Feeds

Files: Core `BrowseViewModel.swift`, `HomeFeed.swift`, `FeedOrder.swift`, `RecommendationLoop.swift`, `FeedTuning.swift`, `InnerTubeAPI+Browse.swift`, `InnerTubeAPI+HomeShelves.swift`; `Views/Common/BrowseFeedList.swift`, `SectionFeedView.swift`. Design: [research/personal-feed-brief.md](research/personal-feed-brief.md).

`BrowseViewModel` loads and pages every feed; `BrowseFeedList` shows it.

- **Featured, signed in:** `HomeFeed` loads the account's YouTube home: the "Recommended" shelf to its end, then the other shelves. `FeedOrder` spreads creators and similar titles. The feed ends with "You're all caught up".
- **Featured, signed out:** new uploads of followed channels start `RecommendationLoop`, which adds related videos. With no followed channels it shows a topic mix.
- **Popular:** topic channels for Music, Gaming, Live and Sports.
- **Subscriptions, signed out:** `LocalSubscriptionFeedService` builds it from the channels followed on the phone.

**Traps**
- 2026-12-28: four parsers build videos (`parseVideoRenderer`, `parseTileRenderer`, `parseLockupViewModel`, `parsePlaylistVideoRenderer`). A filter added to one leaks through the others, so put it in the shared check: `InnerTubeAPI+Unwatchable.swift` (`3a00192`).
- 2026-12-24: some Shorts carry no Shorts marker, only a portrait size inside the thumbnail URL's `sqp` value (QA-028, QA-062).
- 2026-12-22: keep the depth limit of 16 in `parseVideoGroup`. Subscriptions need 13, and a higher limit overflows the stack of a background thread.
- 2026-12-29: a shelf's token and the page's token are different. Mixing them repeats or skips videos.
- 2026-12-24: tokens refresh every hour. Reload feeds only when the user signs in or out, not on every new token (`dcc3bc9`).
- 2026-12-24: saving to Watch later returns no entry token. It is looked up in the playlist when the user removes the video (`6d7aff3`).

## Channel page

Files: `Views/Channel/ChannelView.swift` (page and `SubscribeButton`), `ChannelListView.swift`; Core `InnerTubeAPI+Channel.swift`, `SearchViewModel.swift` (holds `ChannelViewModel`), `AccountSubscriptionStore.swift`, `LocalSubscriptionStore.swift`.

Banner, name and Subscribe, then a Videos / Playlists switch. After scrolling, the switch becomes two floating buttons.
Subscribe acts on the account when signed in and on the phone's own list when signed out.

**Traps**
- 2026-12-23: the real subscribe state comes from the subscribe button in the TV `/next` reply for one of the channel's videos. The subscriptions list is only a fallback (`58bfa6c`).
- 2026-12-24: show a spinner until that reply arrives. Guessing makes the button flip (QA-025).
- 2026-12-22: the floating buttons need `.contentShape(Circle())`, or taps fall through to the video underneath.
- 2026-12-25: show the page only once the channel has loaded. A page without its header makes everything slide down when it appears.
