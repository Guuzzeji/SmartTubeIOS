> status: current (2026-12-29)

# How to release

People install UncTube with AltStore or SideStore. One workflow, `Release`
(`.github/workflows/release.yml`), publishes both channels:

| Channel | Runs | GitHub release | AltStore source |
|---|---|---|---|
| Stable | when you start it by hand | `v5.7`, marked latest | `https://github.com/Guuzzeji/UncTube/releases/latest/download/altstore.json` |
| Nightly | after each merge to `master` that passes the `PR` workflow | `nightly`, a prerelease that is replaced each time | `https://github.com/Guuzzeji/UncTube/releases/download/nightly/altstore.json` |

Each release has two files: an ad-hoc signed IPA, which AltStore re-signs on install, and
`altstore.json`, the AltStore source. Both source addresses are permanent, so installed copies see updates.

## Cut a stable release

1. Run `just changelog` and edit the `Unreleased` section of `CHANGELOG.md`. It is a draft from the
   Conventional Commits since the last tag.
2. Merge it to `master` and wait for the `PR` workflow to pass.
3. On GitHub, open Actions, choose `Release`, then `Run workflow`, and type the version. Or run
   `gh workflow run release.yml -f version=5.7`.

The workflow creates the tag. It stops if the version is malformed, the tag exists, or `PR` has not
passed on that commit.

## Versions

A nightly takes the first two parts of the last stable version and adds the workflow run number:
after 5.7 come 5.7.41, 5.7.42 and so on. The run number is also the build number in both channels. The
values in the Xcode project apply only to local builds.

Both channels use one bundle id, so installing one replaces the other and keeps the data.

## Build an IPA without a release

`just ipa` writes `build/UncTube.ipa`.

## When entitlements or privacy strings change

`scripts/altstore-source.py` reads them from the IPA and the `.entitlements` files. AltStore refuses
an app whose source does not list all of them. Add any new `.entitlements` file to that script.
