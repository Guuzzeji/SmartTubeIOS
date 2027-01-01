---
name: qa-drive
description: Drive the SmartTube iPhone app on a simulator for QA — build, install, launch with args, tap/inspect/screenshot live with the ios-simulator MCP server, script flows with the XCUITest driver harness, record slow-motion video of animations and scan it for flicker, read the accessibility tree. Use for any hands-on testing or verification.
---

# qa-drive

## Simulators (assigned by the leader; never use one you were not given)
`xcrun simctl list devices available` shows names, UDIDs and which are booted. At most 3 booted at once on this Mac.
- **iPhone 17 Pro** is the user's and the default for `just` and `drive.sh`. Its Safari is signed into Google, so device-code sign-in works there.
- The others are for unit tests and signed-out checks; assume their Safari is not signed in.
- Another Claude session may be using a booted simulator. Check `ps aux | grep <UDID>` before you install on one.

The app bundle id is `com.void.unctube.app`. `com.void.smarttube.app`, if installed, is an old build: never drive it.
There is no Simulator.app; the window is DeviceHub.app. Use screenshots, not the GUI.

## Build and install (only fixers do this; explorers use the installed build)
```bash
just sim="<simulator name>" run --uitesting --uitesting-slow-animations
```
It builds, installs and launches, ad-hoc signed. Without that signature the keychain, and so sign-in, is lost on every relaunch.
When several agents build, give each its own folder: `export SMARTTUBE_DERIVED_DATA=~/DevTemp/smarttube/derived-data/<you>`. Fill it first with an APFS clone, which costs no disk: `cp -Rc ~/DevTemp/smarttube/derived-data/xcode "$SMARTTUBE_DERIVED_DATA"`. Delete it when you finish.

Unit tests: `just sim="<simulator name>" test-unit-filter <Suite>`. UI tests: `docs/how-to/run-tests.md`.

## Quick launch + screenshot (no driver needed)
```bash
xcrun simctl terminate <UDID> com.void.unctube.app
xcrun simctl launch <UDID> com.void.unctube.app --uitesting --uitesting-slow-animations --uitesting-tab=account   # tabs: featured popular subscriptions account search
sleep 5; xcrun simctl io <UDID> screenshot /tmp/qa-out/<you>/name.png
xcrun simctl openurl <UDID> "smarttube://video/dQw4w9WgXcQ"      # deep link into the watch page
```
Other launch args: `--uitesting-deeplink-video=<id>`, `--uitesting-sign-out` (this launch only), `--uitesting-slow-animations` (window layers at 1/4 speed; pass it on every manual launch), `--uitesting-inject-queue-video-ids=a,b`, `--uitesting-force-stream-method=<name>`.
App logs: `xcrun simctl spawn <UDID> log stream --predicate 'subsystem == "com.void.unctube.app"' --style compact` (run in background, kill after).

## ios-simulator MCP (live exploring)
Project-scoped server in `.mcp.json`; tools are `mcp__ios-simulator__*` (load them with ToolSearch if they are deferred). Use it to look around and to find a repro; use the driver harness below for anything that must be repeatable, timed or kept.
1. Launch with the `simctl launch` command above. The MCP `launch_app` tool cannot pass launch arguments, so it is filtered out: it would start the app at normal speed.
2. Pass `udid` on **every** call. Without it the server picks any booted simulator, maybe another agent's.
3. `ui_find_element` (search by accessibility id or label) or `ui_describe_all` gives frames in points. Tap the centre of the frame with `ui_tap`. The tab bar shows only as one `Tab Bar` group: relaunch with `--uitesting-tab=<name>`, or tap the icon at its position in `ui_view` (`ui_describe_point` there returns the `tab.*` id). `ui_view` shows the screen; `screenshot` saves a file (use an absolute path in `/tmp/qa-out/<you>/`).
4. `ui_swipe` for scrolls and drags, `ui_type` after tapping the field, `open_url` for `smarttube://` links, `terminate_app` for cold starts.

Recording tools are filtered out too: `stop_recording` kills every simulator recording on the Mac. To record while you drive by hand, see "Animation review".
Needs `idb` once per Mac: `brew tap facebook/fb && brew trust --formula facebook/fb/idb-companion && brew install idb-companion`, then `uv tool install --python 3.12 fb-idb`. If the tools are missing, approve the server with `/mcp`; if they fail, run `idb list-targets`. Sub-agents without MCP access use the driver harness.

## Driver harness (taps, waits, trees, timing)
Write a test class in `scripts/qa/driver/Tests/<You>Driver.swift`, then:
```bash
scripts/qa/drive.sh <ClassName>[/testMethod] <UDID> /tmp/qa-out/<you>
```
Prints `[qa]` lines, assertion failures and the verdict; full log path is printed last. The helper API is in `scripts/qa/driver/Support/QA.swift`:
- `QA.launch([args], signOut:)` (quarter-speed animations by default; run with `QA_SLOW=0` or pass `slow: false` only to measure time), `QA.attach()`, `QA.safari()`
- `QA.shot("name")`, `QA.dumpTree(app, "name")` → files in your out dir; **always dump the tree when a control is missing** and read it to find the real identifier/label.
- `QA.tap("accessibility.id", in: app)`, `QA.element(id, in:)`, `QA.tapTab("search", in: app)`, `QA.firstVideoCard(in:)`
- `QA.wait(element, "label != 'Subscribe'")`, `QA.secondsUntilExists(el)` for load timing
- `QA.type("text", into: field, in: app)`; XCUITest `swipeUp()`, `press(forDuration:thenDragTo:)`, `coordinate(...)` for gestures; `XCUIDevice.shared.orientation = .landscapeLeft` for rotation.
Rules: never `sleep`; use `waitForExistence` / `QA.wait`. One test method per flow. Keep each run under ~3 minutes. Identifiers come from `SmartTubeIOS/Sources/SmartTubeIOS/AccessibilityID.swift`; `docs/qa/TEST-MATRIX.md` lists every screen and control.

## Animation review (slow motion video)
```bash
scripts/qa/record.sh <ClassName>/<testMethod> <UDID> [fps]
```
All UX and e2e runs use slow animations; `QA.launch` does this by default. Frames land in `/tmp/qa-out/<Class>/frames/f-%04d.png`; Read a handful around each transition. Look for: content jump after the transition, double animation, flash of empty state, tab bar / toolbar popping, mis-sized mini player, layout settling after appear, text or icons that blink, colours that jump (tint, background, light/dark).

The script then runs `scripts/qa/flicker.py` on the video at 60 fps. It reports anything that changes and snaps back within 0.2 s, and saves `flicker/flash-NN-{a-before,b-flash,c-after}.png`. Read all three frames of every event: playing video, fast scrolling, pushes that slide past, and the Home Screen before launch also match. Slow animations stretch transitions only; a state flash still lasts one or two frames, so do not rely on the 10 fps frames for it. A change that does not snap back is not reported, so still review the frames.

By hand, while driving with the MCP tools (stop it by its own pid, never `killall`):
```bash
mkdir -p /tmp/qa-out/<you>
xcrun simctl io <UDID> recordVideo --codec h264 --force /tmp/qa-out/<you>/r.mp4 & echo $! > /tmp/qa-out/<you>/rec.pid
# … drive …
kill -INT "$(cat /tmp/qa-out/<you>/rec.pid)"; sleep 2; scripts/qa/flicker.py /tmp/qa-out/<you>/r.mp4
```

## Sign-in on the simulator
Safari on the iPhone 17 Pro simulator is signed into the user's Google account. The app's Sign in button opens `google.com/device?user_code=…` in Safari. In a driver test: tap `account.signInButton` (check the matrix), then `let s = QA.safari()`; `s.wait for the account chooser / "Continue" / "Allow" buttons` and tap them (`s.buttons["Continue"]`, `s.webViews.buttons[...]`, dump `s` tree when unsure), then `QA.attach()` and wait for the signed-in Account card. Never type the user's password; if Google asks for one, stop and report.

## Gotchas
- Simulator cannot decode VP9/AV1 or run PiP: assert stream *selection* and controls, not pixels.
- Tab bar buttons currently expose labels (`Featured`, `Search`), not `tab.*` ids; `QA.tapTab` falls back to the label.
- `element.typeText` can re-tap; prefer `QA.type`. If no software keyboard: `defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false`.
- Never tap the bottom-right tab while the keyboard is up: it hits the mic key and an "Enable Dictation?" system alert blocks the run. Dismiss the keyboard first (tap elsewhere or submit).
- Feeds are live network; a flaky load is not a bug unless reproducible twice.
