# SmartTube Classic: iPhone-only, 2011-style YouTube player

## Context

Today the app ships on iOS, iPadOS, macOS and tvOS. It carries Shorts, RSS, parental controls, widgets and a chip-bar Home. The user wants a hard fork with these properties:

- iPhone only, minimum iOS 26.
- Videos only: no Shorts and no clutter.
- The UX of Apple's built-in iPhone YouTube app (2007–2012), rebuilt with modern Apple design (Liquid Glass) and the unslop principles.
- Background audio, Picture-in-Picture, and quality that follows the network (Wi-Fi vs cellular).

### Decisions (from the user)
1. **Engine:** AVPlayer for every video. The TOS (WKWebView embed) player is only a per-video fallback when extraction fails. This supersedes ADR-0006.
2. **Hard fork:** delete the tvOS, macOS, iPad and Shorts code on branch `iphone-fork`. Upstream fixes get cherry-picked by hand.
3. **Accounts:** the app works fully signed out (local favorites, subscriptions and history). Optional sign-in with the TV device-code flow (`Services/AuthService+DeviceFlow.swift`) syncs subscriptions, playlists and Watch Later.
   - **Multiple Google accounts**, switchable, plus the brand channels inside each one.
   - A dedicated **Account tab** holds history, playlists and account switching.
4. **iOS 26 minimum:** `Tab(role: .search)`, `.tabViewBottomAccessory`, Liquid Glass, and no availability fallbacks.

### What research found
- **2011 app:** tabs were Featured, Most Viewed (Today / This Week / All), Favorites, Search, and More (Most Recent, Top Rated, History, Subscriptions, Playlists).
  - Each row showed thumbnail, title, rating, views, duration and uploader. Tapping a row played the video; the disclosure button opened an info page.
  - The info page had Favorite, Add to playlist, Share, More from uploader, Related, and comments (iOS 5).
  - The player was landscape-only and fullscreen, with Done, a scrubber, and fill/fit on double-tap.
  - Quality depended on the connection. There were no ads and no feed clutter.
- **Not possible:** real "Most viewed / Top rated / Most recent" charts. YouTube removed these, and the codebase has no trending endpoint. Signed-out Home uses `api.search(query: "popular")` (`SmartTubeIOSCore/BrowseViewModel.swift:371`).
- **Not possible:** the 2011 "Edit" button for customizing tabs. It adds code for little value, so the tab set stays fixed.
- **Not possible:** a live video surface inside the tab-bar accessory. The mini player shows the thumbnail instead.
- **Only AVPlayer can do PiP, background audio and a quality cap.** The TOS player can't do any of them:
  - WKWebView has no user activation for PiP (ADR-0007).
  - The repo already confirmed TOS audio doesn't survive backgrounding.
  - TOS has no quality control.
- **AVPlayer building blocks already exist:**
  - `UIBackgroundModes=audio` in Info.plist.
  - The `.playback` audio session (`ViewModels/PlaybackViewModel.swift:472`).
  - `AVPictureInPictureController` setup (`Views/Player/PlayerView+Lifecycle.swift:776-800`).
  - ABR hints (`ViewModels/Managers/PlaybackQualityManager.swift:270-283`, `selectBestVideoFormat` at :537).
  - Now Playing (`PlaybackViewModel+NowPlaying.swift`).
  - An `NWPathMonitor` pattern (`SmartTubeIOSCore/VideoPreloadCache.swift:264-280`).
- **Gaps:**
  - `backgroundPlaybackEnabled` defaults to false (`AppSettings.swift:265`).
  - The background handler doesn't check PiP (`PlayerView+Lifecycle.swift:760-768`).
  - The network state isn't connected to quality.
  - The VISIONOS client (H.264 HLS up to 1080p, no PoToken) is used only on tvOS.

## Product design

### Unslop direction
- **Product:** a calm place to watch YouTube videos and nothing else.
- **Character:** calm, factual, a little nostalgic.
- **World:** the original iPhone YouTube app rebuilt in today's glass: TV-guide listings, and metadata like a library card.
- **Moments:** thumbnails and the video itself carry all the color. The mini player and PiP make playback feel continuous.
- **Signature:** dense two-line metadata rows (`channel · 1.2M views · 3 days ago`) in system type. One accent, system red, used only for the progress bar and Subscribe.

### Design rules
- 4pt spacing grid.
- Sentence case everywhere.
- SF Symbols from `AppSymbol` only.
- No gradients, glows or emoji.
- Glass only on chrome (tab bar, player controls, accessory), never on content.

### Tabs
| Tab | Signed out | Signed in | Backed by |
|---|---|---|---|
| Featured | "popular" search fallback, no sign-in nag | Home rows (FEwhat_to_watch) as one flat list, no chip bar | `BrowseViewModel` `.home` |
| Popular (was "Most viewed") | Segmented Music / Gaming / Live / Sports | Same | existing `fetchMusic/Gaming/Live/Sports` (`InnerTubeAPI+Browse.swift:385-444`) |
| Subscriptions | `LocalSubscriptionFeedService` | FEsubscriptions | `BrowseViewModel` `.subscriptions` |
| Account (was "More") | Sign-in prompt, Favorites (local), History (`LocalWatchHistoryStore`), Channels | Account header (avatar and name; tap it to switch), History (local merged with `FEhistory`), Watch Later, Liked, Playlists (`fetchUserPlaylists`), Favorites, Channels | rewritten `LibraryView` as `AccountView`, `PlaylistViewModel`, `BrowseViewModel` `.history` |
| Search (`Tab(role: .search)`) | Search with filters and history | Same | `SearchViewModel` |

- **Account tab:**
  - The header opens an account sheet that lists every signed-in Google account. Under the active account it lists that account's brand channels (reuse `Views/Common/ChannelSwitcherView.swift` rows).
  - The sheet also has "Add account", which starts the existing device-code `SignInView`, and "Sign out of this account".
  - The Settings gear lives in this tab's toolbar.
  - Signed out, the header becomes a quiet "Sign in" row. Local Favorites and History still work.

### Video row
- New `Views/Common/VideoRow.swift`.
- A 120pt-wide 16:9 thumbnail with a duration badge, using `ThumbnailFillView`.
- Two-line title, then a secondary metadata line.
- Tapping the row plays the video. The 2011 disclosure button becomes a context menu: Favorite, Watch later, Add to playlist, Share, More from channel.

### Watch page
This is a modern version of the 2011 info page. It is a portrait push.

- The 16:9 player is pinned at the top.
- Below it, in order:
  - title and stats
  - a channel row with Subscribe
  - an action row: Favorite, Playlist, Share
  - a collapsed description
  - chapters
  - an Up next list (`fetchNextInfo().relatedVideos`)
  - a Comments row (`CommentsController`)
- Rotating the phone or double-tapping goes fullscreen (existing `LandscapeFullScreenCover`).
- When a video ends, the page highlights the first Up next video, as the 2011 app did. There is no autoplay countdown.

### Player controls
- Restyle the existing `PlayerView+ControlElements` as glass capsules that auto-hide.
- Top: Done and AirPlay.
- Middle: back 10s, play/pause, forward 10s.
- Bottom: scrubber with chapter ticks, PiP, captions, and a More menu (speed, quality, audio track, sleep timer).

### Mini player
- `.tabViewBottomAccessory` showing thumbnail, title and play/pause. Tapping it reopens the watch page.
- It replaces the inset and overlay plumbing in `Views/RootView.swift:136-260`.

### Features
- **Keep:** SponsorBlock, DeArrow, comments, chapters, captions, audio tracks, sleep timer, like/dislike, Now Playing, the Share extension, Crashlytics.
- **Cut:** Shorts, Safari extension, RSS management UI (`Views/RSS/*`; the `LocalSubscriptionFeedService` plumbing stays), downloads code (already compiled out), the Home widget, PIN and parental controls, iCloud sync, Siri/Spotlight `Intents/`, stats for nerds, the chip bar, and the News and Recommended sections.

## Phases
Each phase is its own set of commits and ends green.

### Phase 0: groundwork
- Create branch `iphone-fork`. Copy this plan to `docs/superpowers/plans/` (per CLAUDE.md).
- Write `docs/adr/0010-avplayer-default-tos-fallback.md`. It supersedes 0006, keeps 0007, and marks 0008 moot. Put the Xcode checklist below in it.
- Rewrite the `AGENTS.md` header and gotchas for an iPhone-only, iOS 26 app. Update `docs/architecture.md` and `.claude/rules/swift.md`, which still asks for AppKit and tvOS branches.
- `justfile`: drop `tv_sim` (line 10), `build-tvos` (lines 39-40) and the `"Smart Tube"` format paths. Change `test-unit` and `test-unit-filter` to `xcodebuild test -scheme SmartTubeIOS-Package` on the iOS simulator, because `swift test` builds for macOS. This also clears the known TOSPlayerView macOS compile break.
- **Manual Xcode steps for you** (the hook blocks pbxproj edits):
  1. Delete the targets `Smart Tube`, `SmartTubeTVUITests`, `SafariExtension` and `SmartTubeDownloadWidget`.
  2. `SmartTube` target: set `SUPPORTED_PLATFORMS` to iphoneos and iphonesimulator, `TARGETED_DEVICE_FAMILY=1` and `IPHONEOS_DEPLOYMENT_TARGET=26.0`. Remove `Info-macOS.plist`, the macOS entitlements and the iPad orientation keys.
  3. Share extension and `SmartTubeUITests`: set family 1, iOS 26, and remove macosx.
  4. Remove the references to deleted UI-test files. Each later phase lists the files it deletes.

### Phase 1: platform pruning
- `SmartTubeIOS/Package.swift`: change platforms to `[.iOS(.v26)]`.
- Delete:
  - `Views/Player/PlayerView+tvOS.swift`
  - `Services/MacPresentationAnchor.swift`
  - `SmartTubeApp/Smart Tube/` and `SmartTubeApp/SmartTubeTVApp/`
  - `MainTVTabView` and `MainSidebarView` (`RootView.swift:351-469`)
  - the macOS scenes (`SmartTubeApp/Sources/AppEntry.swift:145-199`)
  - dead code: `Views/Browse/BrowseView.swift` and `SmartTubeIOS/SmartTubeApp.swift`
  - the 12 `TV*` and 2 `Mac*` UI tests, `TVSeekButtonTests` and `VisionOSPlaybackTests`
- Collapse the ~250 `os(tvOS)`/`os(macOS)` sites by keeping the iOS branch. Then remove the `#if os(iOS)` and `canImport(UIKit)` wrappers, which now always succeed, in the `SmartTubeIOS` target. Core keeps its Foundation-only guards.
- Remove the iPad aspect logic that uses `horizontalSizeClass` (`Views/Player/PlayerView.swift:56,109`).
- Remove the macOS-only branches in `+Fallback`. Deleting there is allowed; adding is not.
- Work one directory per commit and run `just build` after each.

### Phase 2: remove Shorts and cut features
- Delete the Shorts files:
  - `Views/Browse/ShortsCardView.swift` and `ShortsRowSection.swift`
  - `Views/Player/ShortsPlayerView*`, `ShortsEmbedPlayerViewModel*`, `ShortsEmbedJS`, `ShortsTOSWebView` and `ShortsEmbedSrcSwapSpike*`
  - Core: `ShortsEmbedURL`, `ShortsEndOfVideoDecision` and `ShortsNavigation`
- Filter Shorts at the parse point in `SmartTubeIOSCore/InnerTubeAPI+VideoRenderers.swift`:
  - Remove the reelShelf, reelItem and shortsLockup parsers (:108, :928, :1265).
  - Add `.filter { !$0.isShort }` in `parseVideoGroup` (:167), `parseVideoGroupRows` (:27), search results and NextInfo.
- Delete the rest:
  - `fetchShorts` and `fetchShortsMore` (`InnerTubeAPI+Browse.swift:210-380`) and their protocol entries (`InnerTubeAPIProtocol.swift:24-25`)
  - `SectionType.shorts`
  - `hideShorts` and `hideLiveShorts` (AppSettings, SettingsStore, SettingsView)
  - the Shorts code in `HomeViewModel` and `BrowseViewModel`
  - the Shorts rows, filters and spike overlay in the views
- Keep `Video.isShort`, which the filter needs. Keep `/shorts/ID` parsing in `YouTubeLinkHandler.swift:47-51`, so those links open as normal videos.
- Delete the code for the cut features listed above. Delete or prune the unit and UI tests that cover Shorts or those features.

### Phase 3: invert the playback engine
1. **`PlayerRouter.open`:** play with AVPlayer by default. Use TOS only when `playerState.fallbackVideoId == video.id`. That flag is set when the AVPlayer sources are exhausted; move the existing `markFallback` idea from `TOSPlayerStateStore.swift:296` into `PlayerStateStore`. Delete `useTOSPlayerOnIOS` (`SettingsStore.swift:35`) and its UI-test launch flag.
2. **VISIONOS on iOS:** add it as the first `StreamSource`, plus a minimal `ResolutionPipeline` called from `loadAsync` before the IOS client. This is the first ADR-0005 adapter. Don't add a branch in `+Fallback`; `exhaustiveRetry` stays as the legacy tail.
3. **Background audio:**
   - Default `backgroundPlaybackEnabled` to true.
   - Set `player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible` where the player is created (around `PlaybackViewModel.swift:464`).
   - Skip `handleBackground()` while PiP is active (`PlayerView+Lifecycle.swift:760-768`).
4. **PiP:** keep `canStartPictureInPictureAutomaticallyFromInline`. Bind the controller to the layer of the persistent player host, so PiP also starts from the mini player.
5. **Network cap:**
   - Add a new `Services/NetworkCostMonitor.swift` (`@MainActor @Observable`, wraps `NWPathMonitor`, exposes `isExpensive || isConstrained`).
   - Add a new `cellularQuality` setting, default 480p. Wi-Fi uses `preferredQuality`.
   - `PlaybackQualityManager` applies the effective cap. HLS uses the existing ABR hints and re-applies them through `reloadHLSItem` when the network changes. Direct MP4 and DASH pass `maxHeight` to `selectBestVideoFormat`; the cap applies from the next video.
   - Keep the thresholds in `PlaybackTuning`.

### Phase 3b: make AVPlayer as reliable as possible
There's no hack that makes AVPlayer play every video. On 2026-10-26 the upstream maintainer concluded AVPlayer can't carry regular videos, and moved upstream to the IFrame player. YouTube changed the working client set five times between August and December 2026. The realistic goal is "nearly every video in under 5 s", with the embed as the safety net.

Layered strategy (from yt-dlp state as of December 2026):

1. **Remote client config. This is the biggest lever.**
   - Add a new `SmartTubeIOSCore/ClientConfig.swift`, a Codable model holding client versions, user agents, source order, timeouts and per-source kill switches.
   - `ClientConfigStore` fetches a JSON file you host, for example a raw GitHub file in your fork. It validates the schema, caches the result and falls back to a bundled default.
   - `InnerTubeClients.swift` constants become the bundled defaults that the config overrides.
   - When YouTube breaks a client, you fix it by editing JSON, not by shipping a new build.
2. **Source order, as `StreamSource` adapters inside one ~10 s budget** (fail fast, no 40 s WebView waits):
   1. `visionos` HLS: no PoToken, no n/sig, H.264 up to 1080p. Played directly.
   2. `mweb`, then `web_safari` HLS, with a per-video (content-bound) PoToken. The token is minted in parallel with step 1 by a pre-warmed `BotGuardWebViewRunner`; the integrity token is reused until `estimatedTtlSecs`.
   3. `tv` client (TV-embedded) HLS. n is solved by the existing WKWebView solver (`YouTubeWebViewHLSExtractor.swift:485-540`). It honors `available_at`, the pre-roll hold.
   4. `YouTubeWebViewHLSExtractor` through the existing `YTHLSProxyLoader` (`ytwebhls://`), with a short timeout.
   5. Embed fallback for that video.
   - Demote `android_vr` and the `ios` client: their formats return 403 or cipher-only formats since August 2026.
   - `exhaustiveRetry` stays as the legacy tail until the new pipeline matches its coverage, then gets deleted.
3. **Adaptive ordering:**
   - Record which source won each load: an `os.Logger` event plus a small on-device ring buffer.
   - Try the most recently winning source first.
   - A hidden diagnostics screen in Settings shows success per source, so you can see breakage before you notice it while watching.
4. **Prefetch:**
   - `VideoPreloadCache` already resolves player info. Extend it to resolve the stream URL for the first visible rows and Up next, on Wi-Fi only (reuse its existing `isExpensive` gate).
   - Taps then start in about 1 s.
5. **Keep signed-out identity for playback.**
   - Browse and library calls use the account's OAuth token. `/player` requests stay anonymous, with one consistent `visitorData` per session.
   - This keeps your Google accounts out of playback-abuse detection; yt-dlp warns of bans when accounts are used for playback.
   - TV-auth playback (`tvauth`) is an opt-in toggle with a warning.
6. **Probe on schedule.** Add a `just probe` recipe that runs `StreamMethodProbeUITests` against the new sources on a device, plus a nightly CI job where possible. Update `docs/research/playing-methods.md`.
- **Deferred until visionos/mweb HLS disappears:**
  - HLS built from adaptive fMP4 with byte ranges, served from a loopback server.
  - A native SABR client (Swift SABR exists only for audio today).
  - Both carry high maintenance cost.

### Phase 3c: multiple Google accounts
- **`TokenManager`** (`SmartTubeIOSCore/TokenManager.swift`):
  - Key the keychain entries by account ID: access token, refresh token, SAPISID and pageId.
  - Keep an `accounts: [StoredAccount]` index plus an `activeAccountID`.
  - Migrate the existing single-account keys into the list on first launch.
- **`AuthService`:**
  - `beginSignIn` adds an account instead of replacing one.
  - `switchAccount(id)` swaps the active tokens, sets `ActiveChannel` to that account's last pageId, and clears per-account caches (feeds, `VideoPreloadCache` auth entries, watch-later membership). It then posts the existing `.activeChannelDidChange`.
  - `signOut(id)` removes one account.
  - Brand channels still use `fetchUserInfo` (`accounts_list`) and `selectChannel` (`AuthService+Channels.swift`), now per account.
- **Local stores** (`LocalWatchHistoryStore`, favorites) stay device-wide and are not tied to an account.
- **Tests:** keychain migration, switching (the right token reaches the request), and removing an account.

### Phase 4: new app shell
- `Views/RootView.swift`: replace `AppSection` with the five tabs above. Add the `.tabViewBottomAccessory` mini player.
- Delete `TabBarLiquidGlassConfigurator` and the `disableLiquidGlass` setting.
- Route every play action through `PlayerRouter`. Add the new tab IDs to `AccessibilityID`.

### Phase 5: screens
- New:
  - `Views/Common/VideoRow.swift`
  - `Views/Popular/PopularView.swift`
  - `Views/Watch/WatchView.swift`, which wraps the `PlayerView` surface and reads the `NextInfo` already loaded by `PlaybackViewModel`
  - Core `LocalFavoritesStore.swift`, an actor that adopts `UserDefaultsBackedStore`
- `HomeView` becomes `FeaturedView`: one list, no chips. Add `SubscriptionsView`.
- Rewrite `LibraryView` as `Views/Account/AccountView.swift`, plus `AccountSwitcherSheet.swift`, which reuses the `ChannelSwitcherView` rows. Remove the Shorts filter from `ChannelView`.
- Slim `SettingsView` down to quality (Wi-Fi and cellular), captions, SponsorBlock, DeArrow, background play, PiP and account.

### Phase 6: polish and tests
- Run the unslop checklist screen by screen: spacing, color, icons, copy, type, layout, details, motion.
- Check Dynamic Type at AX5 and VoiceOver labels.
- Re-baseline lint with `just lint-baseline`.
- Rewrite the smoke plan around the tabs and the watch page.
- Update `CHANGELOG.md`.

## Verification
- **Every phase:** `just build` and `just ci`.
- **Phase 1:** `grep -rn "os(tvOS)\|os(macOS)" SmartTubeIOS SmartTubeApp` returns 0.
- **Phase 2:**
  - `grep -rni shorts SmartTubeIOS/Sources` matches only `isShort` and the link parser.
  - A parser fixture test: reelShelf JSON yields 0 videos.
  - `just test-smoke` passes.
- **Phase 3:**
  - `just test-unit-filter PlayerRouterTests`.
  - New Swift Testing tests: source order (VISIONOS first), effective quality cap (Wi-Fi vs cellular), `selectBestVideoFormat(maxHeight:)`, and fallback to TOS after sources are exhausted.
  - A fake `NetworkCostMonitor` at a protocol seam.
- **Phase 3b:**
  - `ClientConfig` decoding: valid, invalid and missing JSON each fall back to the bundled default.
  - The pipeline respects the budget and order (fake sources).
  - The adaptive ordering picks the last winning source first.
  - The probe on device yields a success rate per source.
- **Phase 3c:**
  - `TokenManager` migration and switching tests.
  - On a device: sign in to two accounts, switch between them, and confirm Subscriptions changes.
- **Real iPhone (required, because the Simulator can't do PiP):**
  - Audio continues with the screen locked.
  - PiP starts when you swipe home.
  - Lock-screen controls work.
  - On cellular (Wi-Fi off), the variant height is 480p or lower, per `docs/how-to/device-logs.md`.
  - A video that can't be extracted falls back to the embed.
- **Phases 4-5:** `just test-smoke`, `just test-ui-one` per screen, and screenshots in light, dark and AX5.
- **Phase 6:** full `just test-ui` (3 workers) and `just ci`.

## Risks
- **Terms and the App Store:** extracting streams, background play and skipping ads break YouTube's terms. Expect sideloading or TestFlight only.
- **Extraction fragility:** this now affects every video. TOS is the safety net, and it has no PiP or background audio.
  - Remote config shortens the time to fix a break from an App Store release to minutes.
  - YouTube can still close every token-free path; the visionos PoToken experiment is already live for some accounts.
- **Account bans:** OAuth-authenticated playback risks Google flagging the account. Playback stays anonymous by default.
- **Manual Xcode steps:** a missed pbxproj step breaks the build, which is why the checklist lives in the ADR. About 40% of UI-test files are deleted or rewritten.
- **Signed-out feeds** are search-based approximations and may be weak or regional.
- **Upstream cherry-picks** won't apply cleanly after Phase 1.
