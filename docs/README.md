# Docs

The index of every doc, and the standard for writing them. `just doc-links` fails when a link is broken or a doc is
missing from this index.

## Index

| Doc | Read it when |
|---|---|
| [architecture.md](architecture.md) | You change code: where things are, how each area works, known traps |
| [CONTEXT.md](CONTEXT.md) | You need the right word, or the type behind a word |
| [adr/README.md](adr/README.md) | You want to change a decision, or know why it was made |
| [adr/template.md](adr/template.md) | You write a new decision record |
| [how-to/run-tests.md](how-to/run-tests.md) | You run tests or set up a simulator |
| [how-to/device-logs.md](how-to/device-logs.md) | You need the app's logs from a test run or an iPhone |
| [how-to/release.md](how-to/release.md) | You release a version or touch the nightly build |
| [how-to/localization.md](how-to/localization.md) | You add or translate text in the app |
| [research/playing-methods.md](research/playing-methods.md) | A stream does not play: clients, errors, probe results, limits set by YouTube |
| [research/smarttube-home-feed.md](research/smarttube-home-feed.md) | You work on the signed-in home feed: how YouTube pages it |
| [research/personal-feed-brief.md](research/personal-feed-brief.md) | You work on Featured: the design and its next steps |
| [qa/BUGS.md](qa/BUGS.md) | You log, fix or look up a `QA-###` bug |
| [qa/TEST-MATRIX.md](qa/TEST-MATRIX.md) | You test a screen: every control and its expected result |
| [qa/PERF-AUDIT.md](qa/PERF-AUDIT.md) | You work on speed: findings from 2026-12-23 |
| [superpowers/plans/2026-12-22-iphone-classic-fork.md](superpowers/plans/2026-12-22-iphone-classic-fork.md) | You want the plan behind the iPhone fork (done) |
| [superpowers/plans/2026-12-29-personal-home-feed.md](superpowers/plans/2026-12-29-personal-home-feed.md) | You want the plan for step 1 of the home feed (done) |

## Where a note goes

| You learned | Write it in |
|---|---|
| Something broke for a reason the code does not show | **Traps** of that area in `architecture.md` |
| How an area works, or which files it uses | That area in `architecture.md` |
| A choice between real alternatives, and why | A new ADR |
| A rule for every change | `CLAUDE.md` |
| Steps someone will repeat | `how-to/`, or a `just` recipe if it can be a command |
| Facts about YouTube or another system | `research/`, with the date you checked |
| A bug that is not fixed yet | `qa/BUGS.md` |
| A new word for a screen or concept | `CONTEXT.md` |
| Something true only on one Mac | Claude's memory, not this repo |

If the code, its tests or git history already say it, do not write it down.

## How to write it

1. **One fact, one place.** Search first (`rg -i <word> docs CLAUDE.md`). Extend what is there, and link instead of repeating.
2. **Use words people search for:** the type name, the exact error text, the name from `CONTEXT.md`.
3. **A trap is one line:** the date, what goes wrong, what to do instead, and the commit or `QA-###`.
   `- 2026-12-28: a pause from the PiP window looked like a stall, so playback restarted. Check the rate-change reason (5a84a5c).`
4. **Describe today.** No plans, progress logs or "fixed!" notes. Plans go in `superpowers/plans/`.
5. **Fix or delete a wrong doc in the same commit** as the code that made it wrong. Do not archive: git keeps the old text.
6. **Keep it short.** `CLAUDE.md` at most 200 lines (CI checks). When `architecture.md` passes about 200, move its largest area to its own file.
