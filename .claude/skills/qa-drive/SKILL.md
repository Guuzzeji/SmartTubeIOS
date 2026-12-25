---
name: qa-drive
description: Drive the SmartTube iPhone app on a simulator for QA — build, install, launch with args, tap/screenshot via the XCUITest driver harness, record slow-motion video of animations, read the accessibility tree. Use for any hands-on testing or verification.
---

# qa-drive

## Simulators (assigned by the leader; never use one you were not given)
| Name | UDID | Use |
|---|---|---|
| iPhone 17 Pro | 633557F0-61D8-4ED3-92E4-7F029B76B33D | user's sim; Safari is signed into Google (device-code sign-in works here) |
| QA-B | EAF8580A-6E10-41AB-A75B-CBA5BBFA3205 | clone of the above |
| QA-C | 50484684-F62D-4F91-9186-B2FBFF673B29 | clone of the above |
| iPhone 17e | 6A2CC01C-BA40-4D34-8A48-1D59A7146477 | extra sim for unit tests and signed-out checks; Safari NOT signed into Google |

All four are booted. The app bundle id is `com.void.smarttube.app`. Max 3 sims on this Mac; never create more.
There is no Simulator.app; the window is DeviceHub.app. Use screenshots, not the GUI.

## Build and install (only fixers do this; explorers use the installed build)
```bash
# build (~1–4 min incremental). Use your own derived-data dir, never share one.
xcodebuild build -workspace SmartTube.xcworkspace -scheme SmartTube \
  -destination "platform=iOS Simulator,id=<UDID>" \
  -derivedDataPath ~/DevTemp/smarttube/derived-data/<your-agent-name> \
  CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY="-" IPHONEOS_DEPLOYMENT_TARGET=26.0 2>&1 | grep -E "error:|BUILD (SUCCEEDED|FAILED)"
# Ad-hoc signing gives the sim build its application-identifier entitlement, so the keychain (sign-in) persists across relaunches. CODE_SIGNING_ALLOWED=NO loses sign-in on every relaunch.
xcrun simctl install <UDID> ~/DevTemp/smarttube/derived-data/<your-agent-name>/Build/Products/Debug-iphonesimulator/SmartTube.app
```
The first build in a fresh derived-data dir takes several minutes. Seed it with an APFS clone (no disk cost): `cp -Rc ~/DevTemp/smarttube/derived-data/xcode ~/DevTemp/smarttube/derived-data/<you>` before the first build. Delete your dir when you finish; the disk is small.
`just` is not installed; run the commands from the `justfile` directly.

## Unit tests
```bash
cd SmartTubeIOS && xcodebuild test -scheme SmartTubeIOS-Package -destination "platform=iOS Simulator,id=<UDID>" \
  -derivedDataPath ~/DevTemp/smarttube/derived-data/<you> -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO \
  -only-testing:SmartTubeIOSTests[/SuiteName] 2>&1 | grep -E "✘|error:|Test run with|TEST SUCCEEDED|TEST FAILED" | tail
```
The repo `SmartTubeUITests` target does not compile (pbxproj references deleted files); do not try to run it.

## Quick launch + screenshot (no driver needed)
```bash
xcrun simctl terminate <UDID> com.void.smarttube.app
xcrun simctl launch <UDID> com.void.smarttube.app --uitesting --uitesting-tab=account   # tabs: featured popular subscriptions account search
sleep 5; xcrun simctl io <UDID> screenshot /tmp/qa-out/<you>/name.png
xcrun simctl openurl <UDID> "smarttube://video/dQw4w9WgXcQ"      # deep link into the watch page
```
Other launch args: `--uitesting-deeplink-video=<id>`, `--uitesting-sign-out` (this launch only), `--uitesting-slow-animations` (window layers at 1/4 speed), `--uitesting-inject-queue-video-ids=a,b`, `--uitesting-force-stream-method=<name>`.
App logs: `xcrun simctl spawn <UDID> log stream --predicate 'subsystem == "com.void.smarttube.app"' --style compact` (run in background, kill after).

## Driver harness (taps, waits, trees, timing)
Write a test class in `scripts/qa/driver/Tests/<You>Driver.swift`, then:
```bash
scripts/qa/drive.sh <ClassName>[/testMethod] <UDID> /tmp/qa-out/<you>
```
Prints `[qa]` lines, assertion failures and the verdict; full log path is printed last. The helper API is in `scripts/qa/driver/Support/QA.swift`:
- `QA.launch([args], slow:, signOut:)`, `QA.attach()`, `QA.safari()`
- `QA.shot("name")`, `QA.dumpTree(app, "name")` → files in your out dir; **always dump the tree when a control is missing** and read it to find the real identifier/label.
- `QA.tap("accessibility.id", in: app)`, `QA.element(id, in:)`, `QA.tapTab("search", in: app)`, `QA.firstVideoCard(in:)`
- `QA.wait(element, "label != 'Subscribe'")`, `QA.secondsUntilExists(el)` for load timing
- `QA.type("text", into: field, in: app)`; XCUITest `swipeUp()`, `press(forDuration:thenDragTo:)`, `coordinate(...)` for gestures; `XCUIDevice.shared.orientation = .landscapeLeft` for rotation.
Rules: never `sleep`; use `waitForExistence` / `QA.wait`. One test method per flow. Keep each run under ~3 minutes. Identifiers come from `SmartTubeIOS/Sources/SmartTubeIOS/AccessibilityID.swift`; `docs/qa/TEST-MATRIX.md` lists every screen and control.

## Animation review (slow motion video)
```bash
scripts/qa/record.sh <ClassName>/<testMethod> <UDID> [fps]
```
Use `QA.launch(slow: true)` inside the test. Frames land in `/tmp/qa-out/<Class>/frames/f-%04d.png`; Read a handful around each transition. Look for: content jump after the transition, double animation, flash of empty state, tab bar / toolbar popping, mis-sized mini player, layout settling after appear.

## Sign-in on the simulator
Safari on all three sims is signed into the user's Google account. The app's Sign in button opens `google.com/device?user_code=…` in Safari. In a driver test: tap `account.signInButton` (check the matrix), then `let s = QA.safari()`; `s.wait for the account chooser / "Continue" / "Allow" buttons` and tap them (`s.buttons["Continue"]`, `s.webViews.buttons[...]`, dump `s` tree when unsure), then `QA.attach()` and wait for the signed-in Account card. Never type the user's password; if Google asks for one, stop and report.

## Gotchas
- Simulator cannot decode VP9/AV1 or run PiP: assert stream *selection* and controls, not pixels.
- Tab bar buttons currently expose labels (`Featured`, `Search`), not `tab.*` ids; `QA.tapTab` falls back to the label.
- `element.typeText` can re-tap; prefer `QA.type`. If no software keyboard: `defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false`.
- Never tap the bottom-right tab while the keyboard is up: it hits the mic key and an "Enable Dictation?" system alert blocks the run. Dismiss the keyboard first (tap elsewhere or submit).
- Feeds are live network; a flaky load is not a bug unless reproducible twice.
