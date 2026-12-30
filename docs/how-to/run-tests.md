> status: current (2026-09-11)

# How to run tests

**When to use:** running unit or UI tests locally, or setting up a fresh simulator.

All commands are `just` recipes (run `just` from the repo root to list them). Don't use
`mcp_xcode_RunAllTests`/`mcp_xcode_RunSomeTests` or any other `mcp_xcode_*` tool to run tests.

## Target simulator

Single source of truth for the iOS/Catalyst target simulator — don't copy this UDID into other
docs, link here instead.

| Property | Value |
|---|---|
| Name | iPhone 17 |
| UDID | `6CEE2FAC-7D50-4BD0-95E2-1361EDD7FAF6` |
| OS | iOS 26.4.1 |

### One-time simulator setup

Disable the crash dialog so a mid-test crash doesn't block subsequent tests (persists across
reboots, reset if the simulator is erased):

```bash
xcrun simctl boot 6CEE2FAC-7D50-4BD0-95E2-1361EDD7FAF6 2>/dev/null; sleep 3
xcrun simctl spawn 6CEE2FAC-7D50-4BD0-95E2-1361EDD7FAF6 \
  defaults write com.apple.CrashReporter DialogType none
```

Verify: `xcrun simctl spawn 6CEE2FAC-7D50-4BD0-95E2-1361EDD7FAF6 defaults read com.apple.CrashReporter DialogType` should print `none`.

## Slow animations

UX and e2e tests run with quarter-speed animations, so motion bugs and flicker are visible.
Every UI suite about screens or controls passes `--uitesting-slow-animations` in its
`launchArguments`; do the same in new suites (arguments in the test plan do not reach the app).
Stream-probe, BotGuard, share-extension and playback-regression suites leave it out. The QA driver
has it on by default; `QA_SLOW=0` turns it off for time measurements.

## Memory ceiling

16 GB Mac Mini. Each simulator clone adds ~500–750 MB RAM (copy-on-write). **3 workers is the
ceiling** — 5 stalls clone boot indefinitely with no output. `justfile` hardcodes 3; don't raise
it without more RAM.

## Commands

- `just test-unit` — Swift Testing package tests, on the iOS simulator.
- `just test-smoke` — `ClassicShellSmokeUITests` only.
- `just test-ui` — all UI tests, 3 parallel workers.
- `just test-ui-one <SmartTubeUITests/Suite/testMethod>` — a single UI test.
- `scripts/qa/record.sh <Class>/<test> <udid>` — records a QA driver test and scans the video for flicker.
- Device/app log capture during a test run: `docs/how-to/device-logs.md`.
