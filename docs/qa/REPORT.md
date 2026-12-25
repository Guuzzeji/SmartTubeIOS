# QA pass report — MVP ship candidate (2026-12-23 → 2026-12-24)

Branch `iphone-fork`, commits `4830bb8..HEAD` (28 commits, 16 fix/perf commits). Unit tests: 983 in 156 suites, green and hermetic (no live network). Every fix was verified on a simulator by the fixer, and 41 rows were re-verified by an independent verifier. Tracker: `BUGS.md` (96 rows). Perf audit: `PERF-AUDIT.md`. Matrix: `TEST-MATRIX.md`.

## Status
| | Count |
|---|---|
| Rows logged | 99 |
| Fixed (incl. 41 independently verified) | 76 |
| Open (all P3) | 10 |
| Closed without code (design / platform / duplicate / deferred) | 13 |

No open P0/P1/P2. Ship gates (signed in on a clone of the user's sim, signed out on a fresh sim) pass end to end: launch, every tab, search, watch, mini player, deep links, rotation, background audio, Watch later round trip, sign-out/sign-in, relaunch keeps session.

## What was broken and is now fixed (highlights)
**Playback and watch page**
- Opening a second video by deep link / Share while one was full screen ended in "cancelled" (QA-037).
- Background play OFF was ignored; the player kept playing after Home (QA-039).
- Watching while signed in never reached YouTube watch history: pings used the signed-out session and the record opened before URLs existed (QA-053, QA-090).
- Failed video left the page on skeletons forever; unavailable deep link showed the raw id (QA-042, QA-069).
- Speed labels "1.2×/1.8×", duplicate "(auto)" in captions, title clipped mid-glyph, Up next without ages, comments spinner forever on a failed page (QA-040/045/047/049/018).

**Account and sign-in**
- Subscribed channels showed "Subscribe" (QA-001); pill vanished when the list fetch failed (QA-004); failures were silent (QA-005).
- "Failed to exchange code for tokens" race on returning from Safari (QA-051); sign-in sheet stuck on a spinner after a decline (QA-009).
- Account > Channels listed only channels with recent uploads and no avatars; now the full list, live-updating (QA-023, QA-055).
- Email shown; switcher closes after sign-out (QA-059, QA-061). The simulator QA build must be ad-hoc signed or the keychain rejects the session (QA-050).

**Feeds, search, lists**
- Search suggestions never appeared; no way back to Browse; Type filter never showed channels/playlists; 4–20 / 20+ minute filters swapped (QA-026, QA-027, QA-073, QA-064).
- A vertical Short leaked into Featured/Popular (QA-028, QA-062); Popular was titled by its category with hidden pages → chips (QA-029).
- Every load failure showed an empty state with no retry; now a shared load-failed state with Try again across feeds, search, playlists, channels, comments (QA-003/007/008/012/020).
- Watch later save could not be undone from the card (API returns no token → lazy lookup) and gave no feedback (QA-011, QA-022, QA-098); upcoming streams read the date as "1223M views" (QA-058).
- Spacing unified (card gap 32, side 16, one row radius), hit targets ≥ 44pt, metadata never clips or wraps to a lone bullet (QA-016, QA-015, QA-031, QA-035, QA-072).

**Performance**
- Watch open: PoToken wait, WebView extraction and diagnostic probes taken off the critical path; VisionOS seed memoised; prefetched data reused (358b04e). Cold card tap → playback 3.7–4.6 s (was 4.0–7.4 s).
- Launch: home feed loads once (was 2–3×), no signed-out flash, refresh keeps content, prefetch debounced and gated on settings, warm API session for channel/search, URLCache 64/256 MB (dcc3bc9).

## Deferred / decisions for the owner
- **QA-054** comment posting/reply/like is a missing feature (post-MVP).
- **QA-052** the sign-in sheet hides the code by design (user's choice); Google's page still says "check the code matches".
- **QA-002 / QA-034** iOS 26 tab bar: identifiers do not reach tab buttons; first tap on a minimized bar only expands it.
- **QA-068** mini player max pinch width is 85% of the screen; lower `MiniPlayerView.widthRange` if that feels too big.
- **QA-093** "Last hour" search option removed; YouTube back-fills it.

## Open P3 rows
QA-091 (prefetch sometimes never finishes; token refresh evicts tracking cache), QA-096 (tracking-URL lookup runs with history off), QA-097 ("cooking" + Under 4 min returns nothing), QA-099 (local Watch later set never reconciled with the server), QA-100 (confirm signed-out subscribe state is local-only), QA-101 (first Back tap after the Wi‑Fi picker), QA-102 (toast host for Favorites / Up next; skeleton width in landscape), QA-103 (a pillarboxed 55 s Short passes the filter), QA-104 (signed-out Subscriptions cards lack channel name/avatar), QA-105 (hidden title label keeps the raw id on a failed deep link).

## How to reproduce the setup
`just build` equivalents must use `CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY="-"` for the simulator (see `.claude/skills/qa-drive/SKILL.md`). Drivers: `scripts/qa/drive.sh <Class> <UDID>`. The repo `SmartTubeUITests` target still references deleted files in `project.pbxproj` and must be cleaned up in Xcode.
