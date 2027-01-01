# Architecture overview

> **Fork status (ADR-0010):** iPhone-only (iOS 26), no Shorts, AVPlayer as the default player, a
> five-tab shell modelled on the 2011 iPhone YouTube app. Plan:
> `docs/superpowers/plans/2026-12-22-iphone-classic-fork.md`.

> How to update this doc: regenerate the module table's line counts with `just metrics`;
> update the target list whenever WS8 changes `Package.swift` targets. This doc describes
> the system as it is, not the target state — see `docs/modernization/PLAN.md` for that.

## Containers

```mermaid
graph TD
    subgraph Apps["App targets (SmartTubeApp/)"]
        iOS["iPhone app (iOS 26)"]
        Share["Share Extension"]
    end
    subgraph Pkg["SmartTubeIOS/ (Swift Package)"]
        UI["SmartTubeIOS<br/>Views, ViewModels, Services"]
        Core["SmartTubeIOSCore<br/>Models, InnerTube API, Stores, Decision engines"]
    end
    subgraph Ext["External systems"]
        InnerTube["InnerTube endpoints<br/>(youtubei.googleapis.com, www.youtube.com)"]
        SponsorBlock["SponsorBlock / DeArrow APIs"]
        WebPlayer["WKWebView-hosted YouTube pages<br/>(TOS player, BotGuard, N-descrambling)"]
        RemoteConfig["Remote ClientConfig<br/>(config/client-config.json)"]
    end

    iOS --> UI
    Share --> Core
    UI --> Core
    Core --> RemoteConfig
    Core --> InnerTube
    Core --> SponsorBlock
    UI --> WebPlayer
    WebPlayer --> InnerTube
```

Dependency direction: `SmartTubeIOSCore` must never import `SmartTubeIOS`, SwiftUI, UIKit, AVFoundation, or WebKit (declared in `Package.swift`, **not currently enforced** — see `docs/modernization/AUDIT.md` §2.1). App targets depend on the package; the package never depends on an app target.

## Modules

| Module / area | Directory | Owner workstream | Notes |
|---|---|---|---|
| `SmartTubeIOSCore` | `SmartTubeIOS/Sources/SmartTubeIOSCore/` | WS6 (core hardening), WS3 (tests) | Should be Foundation-only; currently imports SwiftUI/AVFoundation/JavaScriptCore/ActivityKit/Network too |
| `SmartTubeIOS` (views/view models/services) | `SmartTubeIOS/Sources/SmartTubeIOS/` | WS7 (UI/composition), WS4/WS5 (player) | |
| Playback (`PlaybackViewModel` + AVPlayer path) | `SmartTubeIOS/Sources/SmartTubeIOS/ViewModels/PlaybackViewModel*.swift` | WS4 (seams/pipeline), WS5 (session) | The critical path — see below |
| TOS player (WKWebView embed) | `SmartTubeIOS/Sources/SmartTubeIOS/Views/Player/TOSPlayer*.swift` | WS5 | Per-video last resort (ADR-0010) |
| Stream resolution (JS extractors, descramblers) | `SmartTubeIOS/Sources/SmartTubeIOS/Services/YouTube*.swift`, `BotGuardWebViewRunner.swift` | WS4 | New `StreamResolver` target planned (WS8) |
| App targets, composition roots | `SmartTubeApp/Sources/` | WS7, WS1 | |
| Tests | `SmartTubeIOS/Tests/`, `SmartTubeApp/UITests/` | WS3 | |
| Tooling / CI | repo root, `.github/`, `scripts/`, `justfile` | WS1 | |
| Docs / tasks | `docs/**`, `tasks/**` | WS2 | |

Full file-ownership-during-parallel-work table: `docs/modernization/PLAN.md` §4 (private repo, pending WS2-T2.6).

## Navigation

`RootView` is a `TabView` with five tabs (Featured, Popular, Subscriptions, Account, Search), each
with its own `NavigationStack`. Every list uses `VideoRow`; tapping one goes through `PlayerRouter`.
Channels and playlists push onto the selected tab's stack (`.openChannel`). The watch page
(`WatchView`) is a full-screen cover. Pulling its player down shrinks it, under the finger, into the
floating `MiniPlayerView`; `MiniPlayerLayout` holds the bottom corner both share and the rule for what
a release does (`PlayerStateStore.miniPlayerOrigin` is where the user put the window). The window
hides the cover as it takes the shared player view: UIKit removes the cover a commit later. Audio only
and the TOS fallback dock to `.tabViewBottomAccessory` instead (`MiniPlayerBar`), and audio only never uses Picture in Picture. Settings lives behind the Account tab's gear.

## Full screen

`OrientationManager.shared.isFullScreen` is the only full screen state. The button, a swipe down and
turning the phone change it; both players, the controls and UIKit's orientation mask read it. It is a
singleton because UIKit asks for the mask outside SwiftUI; other state stays in stores injected from
`AppEntry` (ADR-0004). `PlayerStateStore.presentation` only says whether the watch page is open.

## Playback

AVPlayer plays every video; the TOS embed is a per-video last resort (ADR-0010). Resolution runs in this order:

1. A tap reaches `PlayerRouter.open` (`PlayerRouter.swift`), the one routing seam. It opens AVPlayer (`PlayerStateStore` → `PlaybackViewModel.load` → `loadAsync`) unless `PlayerStateStore.fallbackVideoId` marks the video as exhausted.
2. **Pipeline (ADR-0005):** `loadAsync` first runs a `ResolutionPipeline` (`SmartTubeIOSCore/StreamSource.swift`) over an ordered `[any StreamSource]` (visionos, mweb, websafari, tvembedded, webview-hls) within the budget. `ClientConfig` (remote, validated, bundled fallback) sets the order, disabled sources, client versions and budget; the last winning source goes first. `StreamSourceStats` feeds Settings → Playback diagnostics. A resolved `PlayerInfo` plays through `tryAllStreams`.
3. **Legacy path:** if the pipeline fails, `loadAsync` continues unchanged: the primary iOS-client HLS attempt, then `exhaustiveRetry` (`PlaybackViewModel+Fallback.swift`), a hand-written cascade of ~20 branches across 13 named stream methods (`StreamMethodProbeSupport.knownMethods`) plus 6 unnamed ones. New sources go into `StreamSource` adapters, not new branches there.
4. **TOS fallback:** when `exhaustiveRetry` gives up, `PlaybackViewModel.onStreamsExhausted` fires. `PlayerRouter` records `fallbackVideoId`, stops AVPlayer and opens the video in `TOSPlayerViewModel` (WKWebView-hosted IFrame player). TOS fatal errors show an error state and never bounce back.

Quality follows the network: `NetworkCostMonitor` (created in `AppEntry`) pushes `isCostly` into `PlaybackViewModel.updateNetworkCost`, and `PlaybackQualityManager.effectiveQuality` caps `preferredQuality` at `cellularQuality` on costly networks. HLS hints are re-applied to the live item; direct MP4/composition picks apply the cap from the next load. Background audio and PiP stay on AVPlayer (`audiovisualBackgroundPlaybackPolicy = .continuesIfPossible`; the PiP controller lives in `PlayerStateStore`, bound to the persistent host layer, so it also starts from the mini player).

The two players — AVPlayer and TOS — each wire SponsorBlock, watch history and Now Playing on their own; WS5's `PlaybackSession` would unify them.

Full evidence and line numbers: `docs/modernization/AUDIT.md` §2.2.

## Deep links

Three entry adapters converge on one point:

- Share Extension → `YouTubeLinkHandler.videoID`
- Siri Shortcuts
- Custom URL scheme

All three set `browseViewModel.deepLinkedVideo`, which `RootView` observes to open the video through `PlayerRouter`.
