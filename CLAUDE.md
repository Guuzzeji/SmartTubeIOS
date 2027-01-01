# UncTube

Native Swift/SwiftUI YouTube client for iPhone only (iOS 26+). Videos only, no Shorts. A hard fork of SmartTubeIOS (ADR-0010).
Code, targets and the `smarttube://` scheme keep the SmartTube name. User-facing text, the bundle id (`com.void.unctube.app`) and the App Group (`group.com.void.unctube`) say UncTube.

- `SmartTubeIOS/`: Swift package. `SmartTubeIOSCore` holds models, API and stores; `SmartTubeIOS` holds views, view models and services.
- `SmartTubeApp/`: Xcode project with the iPhone app, the Share extension and the UI tests.

## Find things
- Where code lives, how it works, and known traps: `docs/architecture.md`. Read the section for your area before changing it.
- Names of screens and concepts, with the Swift type for each: `docs/CONTEXT.md`.
- Everything else, and how to write docs: `docs/README.md`.
- In Swift, use the LSP tool (`findReferences`, `goToDefinition`) for symbols and `rg` for text. If the first LSP answer is empty, it is still indexing: try again.

## Commands (`just` lists them all)
- `just run`: build, install and open the app on the simulator, with sign-in kept.
- `just test-unit`, `just test-unit-filter <Suite>`: Swift Testing package tests, on the simulator. Plain `swift test` cannot build this package.
- `just test-smoke`: hermetic UI tests. `just test-ui`: all UI tests, live; needs a signed-in simulator (`docs/how-to/run-tests.md`).
- `just ci`: secrets, doc links, format, lint and unit tests. Run it before every commit.
- `just format`, `just lint`: swift-format in place; SwiftLint against the committed baseline.
- `just ipa`: IPA for AltStore. Nightlies publish daily at 11:00 Pacific; a stable release is a manual workflow run that chooses its own version (`docs/how-to/release.md`).
- Another simulator: `just sim="iPhone 17e" run`. Another build folder: set `SMARTTUBE_DERIVED_DATA`.

## Before you say it is done
- **UI change:** `just run`, use the changed control and the states it affects, take a screenshot, and compare it with what was asked. Say what you did not check.
- **Bug fix:** add a test that fails without the fix when the logic can be tested without the network.
- **Surprise:** if the cause was not obvious from the code, add a dated trap to `docs/architecture.md` in the same commit (`/learn`).

## Code rules
- Swift 6 strict concurrency. View models are `@MainActor @Observable`. No `ObservableObject`, `@Published`, Combine, `DispatchQueue` or completion handlers in new code.
- `SmartTubeIOSCore` imports no SwiftUI, UIKit, AVFoundation or WebKit; platform code goes in `SmartTubeIOS`. `AppSettings` and `SponsorBlockSkipManager` are old exceptions, not examples.
- One definition per constant: accessibility ids in `AccessibilityID`, SF Symbols in `AppSymbol`, playback timeouts in `PlaybackTuning`, feed sizes in `FeedTuning`.
- iPhone only: no `#if os(...)`, no iPad, macOS or tvOS code. Never nest `NavigationStack`s.
- No third-party packages, analytics or crash reporting.
- Log with `os.Logger` (subsystem `appSubsystem`), never `print`.
- Unit tests use Swift Testing with fakes at protocol seams: no `Task.sleep`, no live network. UI tests use `AccessibilityID` and `waitForExistence`, never `sleep`, and pass `--uitesting-slow-animations`.
- Never edit `project.pbxproj`, by any tool. A hook blocks Edit and Write, but not shell commands. New package files are picked up on their own; new files under `SmartTubeApp/` must be added in Xcode by the user.
- Commits: Conventional Commits, with the `QA-###` or `#issue` when there is one.
- Pull requests: fill in `.github/PULL_REQUEST_TEMPLATE.md`, tick exactly one Release box and, unless it is `none`, add an entry under `## [Unreleased]` in `CHANGELOG.md`. CI checks both. Never add a version section or a `v*` tag by hand.

## Gotchas
- The Simulator cannot decode VP9/AV1 or run PiP. Test which stream is *selected*, not decoding.
- `evaluateJavaScript` in WKWebView carries no user activation, so Swift cannot start PiP or full screen there.
- Signed-in InnerTube calls use the TVHTML5 client on `youtubei.googleapis.com` with a Bearer token and no API key. For `/browse`, WEB, MWEB, ANDROID and iOS contexts return 400 with that token, whatever the headers, so the phone-style home feed is not reachable (probed 2026-12-25).
- For account info use `account/accounts` with the TVHTML5 context, never `/oauth2/v3/userinfo`.
- AVPlayer plays everything; the TOS embed is a per-video last resort. Add a `StreamSource` for a new way to get a stream, not a branch in `PlaybackViewModel+Fallback.swift`.
- This Mac has 16 GB of memory and a small disk: at most 3 simulators and 2 app builds at once. Delete build folders and simulator clones you made.
- Several Claude sessions may share this checkout. Check `git status` and `git worktree list` before switching branches; use a worktree under `~/DevTemp/smarttube/`.
- Logo: edit and rerun `scripts/render-logo.py`.
