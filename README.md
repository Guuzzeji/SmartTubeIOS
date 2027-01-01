<p align="center">
  <img src="docs/screenshots/logo.png" width="180" alt="UncTube logo: a play button with eyes, eyebrows and a big moustache"/>
</p>

<h1 align="center">UncTube</h1>

<p align="center"><em>What if MrBeast and YouTube Shorts didn't exist in 2027?</em></p>

UncTube is a free, open-source YouTube app for iPhone with no Shorts and no ads. It is a native Swift/SwiftUI client modelled on the classic 2011 iPhone YouTube app: five tabs, plain video lists, background audio, Picture in Picture, SponsorBlock and DeArrow.

**Website:** [guuzzeji.github.io/UncTube](https://guuzzeji.github.io/UncTube/)

## Screenshots

<table>
  <tr>
    <td><img src="docs/screenshots/boot.gif" width="160" alt="Boot animation: Unc wakes up, then fades into the app"/></td>
    <td><img src="docs/screenshots/featured.png" width="160" alt="Featured tab"/></td>
    <td><img src="docs/screenshots/popular.png" width="160" alt="Popular tab"/></td>
    <td><img src="docs/screenshots/watch.png" width="160" alt="Watch page"/></td>
    <td><img src="docs/screenshots/search.png" width="160" alt="Search tab"/></td>
    <td><img src="docs/screenshots/account.png" width="160" alt="Account tab"/></td>
  </tr>
  <tr align="center">
    <td>Boot</td><td>Featured</td><td>Popular</td><td>Watch</td><td>Search</td><td>Account</td>
  </tr>
</table>

## Features

- **Five tabs**: Featured, Popular, Subscriptions, Account, Search
- **No Shorts**: filtered out of every feed
- **Player**: AVPlayer with Picture in Picture, background audio, a mini player and separate quality limits for Wi-Fi and cellular
- **SponsorBlock**: skip, ask or ignore, per category
- **DeArrow**: community titles and thumbnails in place of clickbait
- **Google sign-in**: optional, with multiple accounts
- **Favorites and history**: work without an account
- **Share extension**: send a YouTube link from any app to UncTube

## Install with AltStore

In [AltStore](https://altstore.io) (or SideStore), add this source, then install UncTube from it:

```
https://github.com/Guuzzeji/UncTube/releases/latest/download/altstore.json
```

Or download `UncTube.ipa` from the [latest release](https://github.com/Guuzzeji/UncTube/releases/latest) and open it in AltStore.

### Nightly builds

Every day at 11:00 Pacific time, the newest changes that pass the tests replace the [nightly release](https://github.com/Guuzzeji/UncTube/releases/tag/nightly). It gets changes first, and it can be broken. Its source is:

```
https://github.com/Guuzzeji/UncTube/releases/download/nightly/altstore.json
```

Nightly and stable are the same app to iOS, so installing one replaces the other and keeps your data.

## Build

Needs Xcode 26 or later and an iPhone or simulator on iOS 26 or later.

```bash
git clone https://github.com/Guuzzeji/UncTube
cd UncTube
open SmartTube.xcworkspace
```

1. To run on a device, choose your team under Signing & Capabilities for `SmartTube` and `SmartTubeShareExtension`. The simulator needs no team.
2. Run the `SmartTube` scheme.

The project was called SmartTubeIOS, and the code and targets still use that name.

| Path | Contents |
|---|---|
| `SmartTubeIOS/` | Swift package: models, YouTube API, view models, views |
| `SmartTubeApp/` | Xcode project: app and share extension |
| `docs/` | [Architecture](docs/architecture.md), [decisions](docs/adr/README.md), [how to run tests](docs/how-to/run-tests.md) |
| `site/` | The website: Vite, Preact and Tailwind. `just site` runs it locally |
| `scripts/render-logo.py` | Draws the app icon and launch art |

See [CHANGELOG.md](CHANGELOG.md) for history and the [pull request template](.github/PULL_REQUEST_TEMPLATE.md) before contributing.

## Credits

UncTube is a hard fork of [SmartTubeIOS](https://github.com/milika/SmartTubeIOS) by Milika Delic, itself inspired by [SmartTube for Android](https://github.com/yuliskov/SmartTube). It is not affiliated with YouTube, Google or MrBeast.

## License

[GPL-3.0](LICENSE)
