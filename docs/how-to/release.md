> status: current (2026-12-31)

# How to release

People install UncTube with AltStore or SideStore. One workflow, `Release`
(`.github/workflows/release.yml`), publishes both channels:

| Channel | Runs | GitHub release | AltStore source |
|---|---|---|---|
| Stable | when you start it by hand; it chooses the version | `v5.8.0`, marked latest | `https://github.com/Guuzzeji/UncTube/releases/latest/download/altstore.json` |
| Nightly | every day at 11:00 Pacific time, from the newest commit on `master` that passed the `PR` workflow | `nightly`, a prerelease that is replaced each time | `https://github.com/Guuzzeji/UncTube/releases/download/nightly/altstore.json` |

Each release has two files: an ad-hoc signed IPA, which AltStore re-signs on install, and
`altstore.json`, the AltStore source. Both source addresses are permanent, so installed copies see updates.

## In every pull request

1. Tick exactly one box under Release in the description: major, minor, patch or none.
2. Unless the box is `none`, add an entry under `## [Unreleased]` in `CHANGELOG.md`.

The `Release box` workflow checks both, and checks again when the description is edited.
Titles and commits stay Conventional Commits.

## Cut a stable release

On GitHub, open Actions, choose `Release`, then `Run workflow`. Or run `gh workflow run release.yml`.

The workflow finds the pull requests merged since the last release and bumps the version by the biggest
box among them. To choose the bump yourself, add `-f bump=minor`. It then:

1. moves `Unreleased` in `CHANGELOG.md` into a dated section and commits it as `chore(release): v5.8.0`;
2. builds the IPA from that commit;
3. pushes the commit and the tag to `master`, and publishes the release. The notes are the changelog
   section and the list of pull requests.

It stops before the push if no pull request ticked major, minor or patch, if `Unreleased` is empty, if
`PR` has not passed on that commit, or if the build fails. If something was merged during the build, the
push fails and nothing is released: run the workflow again.

## Nightly

The schedule is in `release.yml`. GitHub can start it late when it is busy. A day is skipped when nothing
new has passed `PR` on `master`. GitHub turns the schedule off after 60 days without activity in the
repository; turn it on again under Actions, `Release`.

## Versions

| Box | After 5.7.1 |
|---|---|
| major | 6.0.0 |
| minor | 5.8.0 |
| patch | 5.7.2 |

A nightly takes the first two parts of the last stable version and adds the workflow run number:
after 5.7.1 come 5.7.41, 5.7.42 and so on. The run number is also the build number in both channels. The
values in the Xcode project apply only to local builds.

Both channels use one bundle id, so installing one replaces the other and keeps the data.

## Build an IPA without a release

`just ipa` writes `build/UncTube.ipa`.

## When entitlements or privacy strings change

`scripts/altstore-source.py` reads them from the IPA and the `.entitlements` files. AltStore refuses
an app whose source does not list all of them. Add any new `.entitlements` file to that script.
