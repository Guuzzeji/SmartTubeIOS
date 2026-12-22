# Architecture overview

> **Fork status (ADR-0010):** this branch is moving to iPhone-only (iOS 26), no Shorts, with AVPlayer as
> the default player. Sections below still describe the pre-fork system until each phase of
> `docs/superpowers/plans/2026-12-22-iphone-classic-fork.md` lands.

> How to update this doc: regenerate the module table's line counts with `just metrics`;
> update the target list whenever WS8 changes `Package.swift` targets. This doc describes
> the system as it is, not the target state — see `docs/modernization/PLAN.md` for that.

## Containers

```mermaid
graph TD
    subgraph Apps["App targets (SmartTubeApp/)"]
        iOS["iOS + Catalyst app<br/>(iPhone/iPad/Mac)"]
        TV["tvOS app"]
        Share["Share Extension"]
        Safari["Safari Web Extension"]
        Widget["Download Widget"]
    end
    subgraph Pkg["SmartTubeIOS/ (Swift Package)"]
        UI["SmartTubeIOS<br/>Views, ViewModels, Services"]
        Core["SmartTubeIOSCore<br/>Models, InnerTube API, Stores, Decision engines"]
    end
    subgraph Ext["External systems"]
        InnerTube["InnerTube endpoints<br/>(youtubei.googleapis.com, www.youtube.com)"]
        SponsorBlock["SponsorBlock / DeArrow APIs"]
        Firebase["Firebase (Crashlytics, Analytics)"]
        iCloudKVS["iCloud Key-Value Store"]
        WebPlayer["WKWebView-hosted YouTube pages<br/>(TOS player, BotGuard, N-descrambling)"]
    end

    iOS --> UI
    TV --> UI
    Share --> Core
    Safari -.->|"re-implements YouTubeLinkHandler.videoID in JS"| Core
    Widget --> Core
    UI --> Core
    Core --> InnerTube
    Core --> SponsorBlock
    UI --> Firebase
    Core --> iCloudKVS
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
| TOS player (WKWebView embed) | `SmartTubeIOS/Sources/SmartTubeIOS/Views/Player/TOSPlayer*.swift` | WS5 | Default player on iOS (ADR pending, WS2-T2.3) |
| Shorts embed player | `SmartTubeIOS/Sources/SmartTubeIOS/Views/Player/ShortsEmbed*.swift` | WS5 | |
| Stream resolution (JS extractors, descramblers) | `SmartTubeIOS/Sources/SmartTubeIOS/Services/YouTube*.swift`, `BotGuardWebViewRunner.swift` | WS4 | New `StreamResolver` target planned (WS8) |
| App targets, composition roots | `SmartTubeApp/Sources/`, `SmartTubeApp/Smart Tube/` | WS7, WS1 | |
| Tests | `SmartTubeIOS/Tests/`, `SmartTubeApp/UITests/` | WS3 | |
| Tooling / CI | repo root, `.github/`, `scripts/`, `justfile` | WS1 | |
| Docs / tasks | `docs/**`, `tasks/**` | WS2 | |

Full file-ownership-during-parallel-work table: `docs/modernization/PLAN.md` §4 (private repo, pending WS2-T2.6).

## Playback

AVPlayer plays every video; the TOS embed is a per-video last resort (ADR-0010). Resolution runs in this order:

1. A tap reaches `PlayerRouter.open` (`PlayerRouter.swift`), the one routing seam. It opens AVPlayer (`PlayerStateStore` → `PlaybackViewModel.load` → `loadAsync`) unless `PlayerStateStore.fallbackVideoId` marks the video as exhausted.
2. **Pipeline (ADR-0005):** `loadAsync` first runs a `ResolutionPipeline` (`SmartTubeIOSCore/StreamSource.swift`) over an ordered `[any StreamSource]` within `PlaybackTuning.streamResolutionBudget`. Today it holds one adapter, `VisionOSHLSSource` (VISIONOS client, token-free H.264 HLS ≤ 1080p). A resolved `PlayerInfo` plays through `tryAllStreams`.
3. **Legacy path:** if the pipeline fails, `loadAsync` continues unchanged: the primary iOS-client HLS attempt, then `exhaustiveRetry` (`PlaybackViewModel+Fallback.swift`), a hand-written cascade of ~20 branches across 13 named stream methods (`StreamMethodProbeSupport.knownMethods`) plus 6 unnamed ones. New sources go into `StreamSource` adapters, not new branches there.
4. **TOS fallback:** when `exhaustiveRetry` gives up, `PlaybackViewModel.onStreamsExhausted` fires. `PlayerRouter` records `fallbackVideoId`, stops AVPlayer and opens the video in `TOSPlayerViewModel` (WKWebView-hosted IFrame player). TOS fatal errors show an error state and never bounce back.

Quality follows the network: `NetworkCostMonitor` (created in `AppEntry`) pushes `isCostly` into `PlaybackViewModel.updateNetworkCost`, and `PlaybackQualityManager.effectiveQuality` caps `preferredQuality` at `cellularQuality` on costly networks. HLS hints are re-applied to the live item; direct MP4/composition picks apply the cap from the next load. Background audio and PiP stay on AVPlayer (`audiovisualBackgroundPlaybackPolicy = .continuesIfPossible`; the PiP controller lives in `PlayerStateStore`, bound to the persistent host layer, so it also starts from the mini player).

Three players — AVPlayer, TOS, Shorts embed — each independently wire SponsorBlock, watch-history and Now Playing rather than sharing one interface; WS5 introduces `PlaybackSession` to unify them once WS4's seams exist.

Full evidence and line numbers: `docs/modernization/AUDIT.md` §2.2.

## Deep links

Four entry adapters converge on one point:

- Share Extension → `YouTubeLinkHandler.videoID`
- Siri Shortcuts
- Safari Web Extension (re-implements `YouTubeLinkHandler.videoID` in JavaScript, kept in sync by hand with a policing test — a duplication WS6 should resolve)
- Custom URL scheme

All four set `browseViewModel.deepLinkedVideo`, which `AppEntry`/`BrowseView` observes to open the player. There is no router; navigation state (`selectedVideo`, `selectedPlaylist`, `channelDestination`, `showSignIn`) is re-declared per-view in 6-7 places (WS7-T7.x introduces `AppRouter`).
