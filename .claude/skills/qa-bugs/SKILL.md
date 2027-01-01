---
name: qa-bugs
description: How the QA swarm logs, claims, fixes and verifies bugs in docs/qa/BUGS.md. Load before adding a bug row, picking up a fix, or verifying one.
---

# qa-bugs

Tracker: `docs/qa/BUGS.md`. Test matrix: `docs/qa/TEST-MATRIX.md`. Read the tracker before adding a row; duplicate symptoms get a note on the existing row, not a new ID.

## Logging (explorers, auditors)
1. Reproduce twice. One-off network flakes are not bugs.
2. Capture evidence: screenshot (`QA.shot`) or frame range, plus the tree dump when a control is missing. Put files in `/tmp/qa-out/<you>/`.
3. Append a row with the next free `QA-###`, severity per the table in BUGS.md, exact repro (launch args, sequence of taps, signed in or out), evidence path, status `open`.
4. Missing-feature findings (something a YouTube client needs and the app lacks, e.g. no subscription state on channel page) are bugs too: log as P1 with area and the screen.
5. Padding/spacing: say which two elements, measured gap in points from the screenshot (scale 3x: px / 3), and the expected gap (match the sibling screen that does it right).
6. Animation and flicker: run with slow animations, record with `scripts/qa/record.sh`, and give the `flicker/flash-NN-*` frames or the frame range as evidence. Say what flashes (colour, text, layout) and for how many frames.
7. Do not edit app code. Do not change status beyond `open`.

## Fixing (fixers)
1. Row status is set to `fixing:<you>` by the leader; only work on rows assigned to you.
2. Root cause, not symptom: grep every caller; the fix goes where all paths route through. No refactors, no renames, no new abstractions, no concept changes. Follow the code rules in `CLAUDE.md`.
3. Stay inside your assigned area's files. If the fix needs a file another fixer owns, stop and report.
4. Prove it: a failing unit test first when the logic is testable without network (Swift Testing, fakes at protocol seams), else a driver test in `scripts/qa/driver/Tests/` that fails before and passes after.
5. Build with your own derived-data dir, install on your assigned sim, re-run the repro from the row with slow animations on. Run the related unit test suite. Keep the tree compiling at all times.
6. Do not commit. Report: files touched, root cause in two sentences, how verified, row IDs. The leader commits with `fix(<area>): … (QA-###)`.

## Verifying (verifiers)
1. Pull the row's repro and run it on your sim against the leader's latest install (the leader tells you the build is installed).
2. Read the diff (`git diff` or the commit) for scope creep, duplicated constants, `print`, `DispatchQueue`, `Task.sleep`, `#if os`, nested `NavigationStack`, hard-coded identifiers. Those are rejection reasons.
3. Check neighbours: the same control on sibling screens, signed-in and signed-out, portrait and landscape where relevant.
4. Report `verified` or `reopened` with evidence paths and the reason. Do not edit code.
