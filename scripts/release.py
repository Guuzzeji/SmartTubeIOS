#!/usr/bin/env python3
"""Versions and changelog sections for the workflows (docs/how-to/release.md).

    scripts/release.py check < body.md                     # one Release box ticked, and a changelog entry
    scripts/release.py next v5.7.1 auto < pull-requests.json  # print the version after v5.7.1
    scripts/release.py cut 5.8.0                           # move "Unreleased" into a 5.8.0 section
    scripts/release.py notes [5.8.0]                       # print one section, by default "Unreleased"
    scripts/release.py test

`next` reads `gh pr list --state merged --json body,mergeCommit` and counts only the pull
requests whose merge commit is not in the previous release.
"""

import json
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

CHANGELOG = Path(__file__).resolve().parent.parent / "CHANGELOG.md"
BUMPS = ["major", "minor", "patch"]  # biggest first
BOX = re.compile(r"^\s*- \[x\] (major|minor|patch|none)\b", re.IGNORECASE | re.MULTILINE)


def boxes(body: str) -> list[str]:
    return [box.lower() for box in BOX.findall(body)]


def section(changelog: str, name: str) -> str:
    found = re.search(rf"^## \[{re.escape(name)}\].*\n((?:(?!## ).*(?:\n|\Z))*)", changelog, re.MULTILINE)
    return re.sub(r"\n---\s*\Z", "", found[1]).strip() if found else ""


def check(body: str, changelog: str) -> None:
    ticked = boxes(body)
    if len(ticked) != 1:
        sys.exit("::error::Tick exactly one box under Release in the pull request description")
    if ticked != ["none"] and not section(changelog, "Unreleased"):
        sys.exit("::error::Add an entry under ## [Unreleased] in CHANGELOG.md")


def next_version(previous: str, bump: str, bodies: list[str]) -> str:
    if bump == "auto":
        ticked = {box for body in bodies for box in boxes(body)}
        bump = next((b for b in BUMPS if b in ticked), "")
        if not bump:
            sys.exit(f"::error::Nothing to release: no pull request since {previous} ticked major, minor or patch")
    parts = [int(part) for part in previous.removeprefix("v").split(".")]
    parts += [0] * (3 - len(parts))  # v5.7 is 5.7.0
    place = BUMPS.index(bump)
    return ".".join(map(str, [*parts[:place], parts[place] + 1, *[0] * (2 - place)]))


def cut(changelog: str, version: str, date: str) -> str:
    return changelog.replace("## [Unreleased]\n", f"## [Unreleased]\n\n## [{version}] – {date}\n", 1)


def test() -> None:
    body = "- [ ] major: x\r\n- [X] minor: y\r\n- [ ] patch: z\r\n- [ ] none: w"
    assert boxes(body) == ["minor"]
    patch, none = "- [x] patch: fixes", "- [x] none: docs"
    assert next_version("v5.7.1", "auto", [patch, body, none]) == "5.8.0"
    assert next_version("v5.7.1", "auto", [patch, none]) == "5.7.2"
    assert next_version("v5.7", "patch", []) == "5.7.1"
    assert next_version("v5.7.1", "major", []) == "6.0.0"
    log = "# Changelog\n\n## [Unreleased]\n\n### Fixed\n- A\n\n---\n\n## [5.7] – 2026-12-31\n- B\n"
    assert section(log, "Unreleased") == "### Fixed\n- A"
    done = cut(log, "5.7.1", "2027-01-01")
    assert section(done, "Unreleased") == ""
    assert section(done, "5.7.1") == "### Fixed\n- A"
    assert section(done, "5.7") == "- B"
    check(patch, log)
    check(none, done)
    for bad in [
        lambda: check("", log),
        lambda: check(patch + "\n" + none, log),
        lambda: check(patch, done),
        lambda: next_version("v5.7.1", "auto", [none]),
    ]:
        try:
            bad()
        except SystemExit:
            continue
        raise AssertionError("should have failed")


def main(command: str, *args: str) -> None:
    changelog = CHANGELOG.read_text(encoding="utf-8")
    if command == "check":
        check(sys.stdin.read(), changelog)
    elif command == "next":
        previous, bump = args
        new = subprocess.run(
            ["git", "rev-list", f"{previous}..HEAD"], check=True, capture_output=True, text=True
        ).stdout.split()
        merged = [pr["body"] for pr in json.load(sys.stdin) if (pr["mergeCommit"] or {}).get("oid") in new]
        version = next_version(previous, bump, merged)
        if not section(changelog, "Unreleased"):
            sys.exit("::error::Nothing under ## [Unreleased] in CHANGELOG.md")
        print(version)
    elif command == "cut":
        CHANGELOG.write_text(cut(changelog, args[0], f"{datetime.now(timezone.utc):%Y-%m-%d}"), encoding="utf-8")
    elif command == "notes":
        print(section(changelog, args[0] if args else "Unreleased"))
    elif command == "test":
        test()
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(*(sys.argv[1:] or ["help"]))
