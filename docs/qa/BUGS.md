# QA bug tracker (MVP pass, started 2026-12-23)

Single source of truth for the QA swarm. The leader session owns status changes
from `fixing` onward; explorers and auditors only *add* rows and attach evidence.

## Severity
- **P0** crash, data loss, cannot play video, cannot sign in.
- **P1** feature broken or missing for a usable YouTube client (e.g. subscribe state wrong, feed empty, control does nothing).
- **P2** UX defect: padding/spacing, truncation, animation glitch, wrong state shown briefly, slow load that feels broken.
- **P3** polish, nice to have.

## Status lifecycle
`open` → `fixing:<agent>` → `fixed:<sha>` → `verified` (or `reopened` / `wontfix:<reason>`).

## Row format
```
| QA-### | P# | area | one-line symptom | repro (launch args, taps) | evidence path | status |
```
Evidence lives under `/tmp/qa-out/<agent>/…` (png, txt tree, mp4). Paste the exact path.
Areas: feeds, search, watch, player, miniplayer, channel, playlist, account, signin, settings, perf, a11y.

## Bugs

| ID | Sev | Area | Symptom | Repro | Evidence | Status |
|---|---|---|---|---|---|---|
| QA-001 | P1 | channel | Subscribed channels show "Subscribe" when signed in; subscription state not read from account | sign in, open any subscribed channel | reported by user | fixing:fixer-channel |
| QA-002 | P2 | a11y | Tab bar buttons expose no `tab.*` accessibility identifiers (only labels); repo UI tests that use `AccessibilityID.Tab` cannot find tabs | launch, dump tree | /tmp/qa-out/tree-search.txt | open |

## Perf / networking findings
(Separate table: measurements, not defects.)

| ID | Screen | Metric | Cold | Warm | Notes | Status |
|---|---|---|---|---|---|---|
