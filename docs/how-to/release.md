> status: current (2026-12-27)

# How to cut a release

> Publishing from a tag is off for now: the `push` trigger in `.github/workflows/release.yml` is
> commented out. Restore it before step 3.

**When to use:** publishing a build that people install with AltStore or SideStore.

1. Run `just changelog` and edit the `Unreleased` section of `CHANGELOG.md`. It is a draft from the
   Conventional Commits since the last tag.
2. Run `just ci`, then commit and push `master`.
3. Tag and push: `git tag v5.7 && git push origin v5.7`.

The `Release IPA` workflow (`.github/workflows/release.yml`) builds the app, then creates a GitHub
release with two files:

- `UncTube.ipa` — ad-hoc signed; AltStore re-signs it on install.
- `altstore.json` — the AltStore source. Its permanent address is
  `https://github.com/Guuzzeji/UncTube/releases/latest/download/altstore.json`, so installed copies
  see the update.

The tag sets the version and the workflow run number sets the build number. The values in the Xcode
project apply only to local builds.

## Build an IPA without a release

- On GitHub: run the `Release IPA` workflow by hand and download the `UncTube-ipa` artifact.
- Locally: `just ipa` writes `build/UncTube.ipa`.

## When entitlements or privacy strings change

`scripts/altstore-source.py` reads them from the IPA and the `.entitlements` files. AltStore refuses
an app whose source does not list all of them. Add any new `.entitlements` file to that script.

## TestFlight

`scripts/testflight_upload.sh <build>` archives and uploads through the Apple account in Xcode.
