# UncTube — agent guide

Native Swift/SwiftUI YouTube client for iPhone only (iOS 26+). Videos only, no Shorts. Hard fork, see ADR-0010.
Formerly SmartTubeIOS: code, targets and the `smarttube://` scheme keep the old name; user-facing text, the bundle id (`com.void.unctube.app`) and the App Group (`group.com.void.unctube`) say UncTube. Logo: edit and rerun `scripts/render-logo.py`.
Package `SmartTubeIOS/` (targets `SmartTubeIOSCore` = Foundation-only models/API/stores,
`SmartTubeIOS` = SwiftUI views, view models, services) + Xcode project `SmartTubeApp/`
(iPhone app, Share extension, UI-test target).
Architecture map: docs/architecture.md · Glossary: CONTEXT.md · Decisions: docs/adr/ · Plan: docs/superpowers/plans/2026-12-22-iphone-classic-fork.md

## Commands (always via `just`; run `just` to list)
- `just ci` — secrets check + format check + lint + unit tests. Run before every commit.
- `just build` — iPhone simulator build, no signing needed.
- `just test-unit` / `just test-unit-filter <Name>` — Swift Testing package tests, run on the iOS simulator.
- `just test-smoke` — hermetic shell UI tests. `just test-ui` — all UI tests, live (needs signed-in simulator; 3 workers max, see docs/how-to/run-tests.md).
- `just ipa` — ad-hoc signed Release IPA for AltStore in `build/`. Nightlies publish daily at 11:00 Pacific; a stable release is a manual workflow run that chooses its own version (docs/how-to/release.md).
- `just format` — swift-format in place. `just lint` — SwiftLint against the committed baseline.

## Rules that differ from defaults
- Swift 6 strict concurrency everywhere. View models are `@MainActor @Observable`. No `ObservableObject`, `@Published`, Combine, `DispatchQueue`, completion handlers in new code.
- `SmartTubeIOSCore` must stay Foundation-only (no SwiftUI/UIKit/AVFoundation/WebKit). Put platform code in `SmartTubeIOS`.
- One definition per constant/identifier/threshold. Accessibility identifiers come from `AccessibilityID`; SF Symbols from `AppSymbol`; playback timeouts from `PlaybackTuning`.
- iPhone only: no `#if os(...)` branches, no iPad/macOS/tvOS code. Never nest `NavigationStack`s.
- No analytics or crash-reporting SDKs; the package has no third-party dependencies.
- Never hand-edit `project.pbxproj` (a hook blocks it). New Swift files under synchronized folders are picked up automatically; UI-test files must be added in Xcode.
- Tests: Swift Testing for unit tests; no `Task.sleep`, no live network, fakes at protocol seams. UI tests use `AccessibilityID` and `waitForExistence`, never `sleep`.
- Logging via `os.Logger` (subsystem `AppSubsystem`), never `print`.
- Commits: Conventional Commits with the task ID, e.g. `fix(player): … (#312)`.
- Pull requests: fill in `.github/PULL_REQUEST_TEMPLATE.md`, tick exactly one Release box and, unless it is `none`, add an entry under `## [Unreleased]` in `CHANGELOG.md`. CI checks both. Never add a version section or a `v*` tag by hand.

## Gotchas
- The Simulator cannot decode VP9/AV1 and cannot run PiP; assert stream *selection* in tests, not decoding.
- WKWebView `evaluateJavaScript` has no user activation: PiP/fullscreen cannot be triggered from Swift.
- Authenticated InnerTube calls use the TVHTML5 client on youtubei.googleapis.com with a Bearer token and no API key; the WEB client rejects Bearer tokens. Never call `/oauth2/v3/userinfo` for account info (the TV OAuth client isn't Data-API-v3-enabled) — use `account/accounts` with the TVHTML5 context instead. The token is bound to the TVHTML5 *body context* for `/browse`: WEB, MWEB, ANDROID and iOS contexts all return 400 with it, whatever the headers (probed 2026-12-25), so the phone-style home feed is not reachable.
- UI and UX tests run with quarter-speed animations (`--uitesting-slow-animations`, on by default in `scripts/qa/`; add it to `launchArguments` in new UI suites) to expose motion bugs and flicker; use `QA_SLOW=0` only to measure time. Live simulator control: `ios-simulator` MCP server (`.mcp.json`), usage in `.claude/skills/qa-drive/SKILL.md`.
- The 16 GB build Mac stalls with > 3 parallel simulator clones; `just` hardcodes 3.
- AVPlayer is the default player; the TOS embed is only a per-video fallback (ADR-0010). Do not add branches to `PlaybackViewModel+Fallback.swift`; add a `StreamSource`.
- `swift test` cannot build the iOS-only package; use `just test-unit` (iOS simulator).

## Where things are
- Playback: docs/architecture.md#playback · Tests how-to: docs/how-to/run-tests.md · Device logs: docs/how-to/device-logs.md
- Tasks: tasks/README.md (open items) · Modernization program: docs/modernization/PLAN.md
