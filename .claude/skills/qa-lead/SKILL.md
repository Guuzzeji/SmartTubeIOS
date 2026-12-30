---
name: qa-lead
description: Leader runbook for the SmartTube QA swarm — how to assign simulators and areas, which model to use per role, how waves run (explore → fix → verify), how to commit fixes and keep docs/qa/BUGS.md authoritative. Load when coordinating QA sub-agents.
---

# qa-lead

Roles live in `.claude/agents/`: `qa-explorer` (sonnet), `qa-auditor` (sonnet; opus for perf), `qa-fixer` (opus), `qa-verifier` (sonnet). Spawn them as `general-purpose` agents with a `model` override and tell them to read their role file first (role files are only auto-registered at session start). Skills they load: `qa-drive`, `qa-bugs`.

## Resources (this Mac: 16 GB, 3 simulators max)
- Sims and UDIDs: see `qa-drive`. One agent per sim at a time. Explorers and verifiers need a sim for the whole task; fixers need one only for the final repro, so start them sim-less and hand a sim over when an explorer finishes.
- One derived-data dir per agent (`~/DevTemp/smarttube/derived-data/<agent>`), seeded by copying `…/xcode`. At most 2 concurrent app builds.
- Explorers and verifiers use the `ios-simulator` MCP server (`.mcp.json`) for live exploring. It is shared by all agents, so every call needs the agent's own `udid`.
- UX and e2e runs keep slow animations on; `QA_SLOW=0` is only for timing work.
- Only the leader installs builds onto sims and only the leader commits.

## Wave loop
1. **Explore**: 2–3 explorers on disjoint areas + 1–2 auditors (no sim). Collect rows in `docs/qa/BUGS.md`.
2. **Triage**: dedupe, set severity, group rows by area/files so fixers never share a file. Set `fixing:<agent>`.
3. **Fix**: one fixer per area group, sim-less. On report: read the diff yourself (`git diff --stat`, then the hunks), check rules (`.claude/rules/swift.md`), build once into `…/derived-data/xcode`, run `just`'s unit-test command, install on all three sims.
4. **Verify**: verifier per fixed group on a sim. `verified` → commit `fix(<area>): <symptom> (QA-###, QA-###)`; `reopened` → back to the same fixer with the verifier's evidence.
5. Repeat with the next explorer sweep focused on regressions and un-tested matrix rows.

## Disk
Small disk. Seed caches with `cp -Rc`, max 2 concurrent app builds, delete `derived-data/<agent>` the moment an agent reports. End of pass: delete every agent cache, `~/DevTemp/smarttube/qadriver-*`, and the sim clones (`xcrun simctl delete QA-B QA-C`); keep `derived-data/xcode`.

## Commit hygiene
- One commit per bug group, Conventional Commits, QA IDs in the subject. Run format check + lint + unit tests before each commit (`justfile` recipes, run directly; `just` is missing).
- Never commit explorer driver files that are broken; they live in `scripts/qa/driver/Tests/` and must compile for every agent's `drive.sh`. If one breaks the driver build, delete it.
- Ship gate for the MVP: no open P0/P1, no unexplained flicker event on the main transitions, unit tests green, every tab + watch + sign-in flow re-run on a clean install.
