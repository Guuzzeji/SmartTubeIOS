# How to run tests

**When to use:** running unit or UI tests locally, or setting up a fresh simulator.

All commands are `just` recipes; `just` lists them.

## Simulator

The default is iPhone 17 Pro, set in `justfile` and `scripts/qa/drive.sh`. CI sets `SMARTTUBE_SIM` in
`.github/workflows/pr.yml`. Use another one with `just sim="iPhone 17e" test-unit`.

Turn off the crash dialog once per simulator, so a crash in one test does not block the next ones:

```bash
xcrun simctl spawn "iPhone 17 Pro" defaults write com.apple.CrashReporter DialogType none
```

## Slow animations

UX and e2e tests run with quarter-speed animations, so motion bugs and flicker are visible.
Every UI suite about screens or controls passes `--uitesting-slow-animations` in its
`launchArguments`; do the same in new suites (arguments in the test plan do not reach the app).
Stream-probe, BotGuard, share-extension and playback-regression suites leave it out. The QA driver
has it on by default; `QA_SLOW=0` turns it off for time measurements.

## Memory ceiling

16 GB Mac. Each simulator clone adds ~500–750 MB RAM (copy-on-write). **3 workers is the
ceiling** — 5 stalls clone boot indefinitely with no output. `justfile` hardcodes 3; don't raise
it without more RAM.

## Commands

- `just test-unit` — Swift Testing package tests, on the iOS simulator.
- `just test-smoke` — `ClassicShellSmokeUITests` only.
- `just test-ui` — all UI tests, 3 parallel workers.
- `just test-ui-one <SmartTubeUITests/Suite/testMethod>` — a single UI test.
- `scripts/qa/record.sh <Class>/<test> <udid>` — records a QA driver test and scans the video for flicker.
- Device/app log capture during a test run: `docs/how-to/device-logs.md`.
