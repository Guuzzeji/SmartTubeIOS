---
name: learn
description: Saves what was just learned about this codebase in the right doc, and corrects docs that turned out wrong. Use after a fix whose cause was not obvious, when a doc contradicts the code, when the user corrects how something works, or when the user says "learn this", "remember how this works", "write that down" or "update the docs".
---

# Learn

The standard is `docs/README.md`: "Where a note goes" and "How to write it". Read it first.

1. List what this session showed that the code, its tests and git history do not already say. Often that is one thing, or nothing. If nothing, say so and stop.
2. Check each one against the code. Write only what you confirmed; say how you know if it came from a test or a probe.
3. Search for it: `rg -i '<type name or error text>' docs CLAUDE.md`. Correct or extend the line you find before adding a new one.
4. Write it where the table says. Delete anything nearby that is now wrong.
5. Run `just doc-links`. Commit it with the code change it belongs to, if the user asked for a commit.
6. Tell the user in one line per note: what was added, and where.
