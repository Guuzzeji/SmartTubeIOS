# Glossary

The word we use, what it means, and the type to search for. Use these words in code, commits and docs.
How the parts work together is in [architecture.md](architecture.md). Add a term when a change brings in a new concept;
delete it when the concept goes.

## Screens

| Term | Meaning | In code |
|---|---|---|
| Tab | One of the five: Featured, Popular, Subscriptions, Account, Search | `RootView` |
| Card, row | One video in a list: a large card in feeds, a small row elsewhere | `VideoRow` |
| Watch page | Portrait page with the player on top, then info, Up next and comments | `WatchView` |
| Up next | The related videos under the player | `relatedVideos` |
| Full screen | The player in landscape. Not the same as "the watch page is open" | `OrientationManager.isFullScreen` |
| Floating player | The minimized video window the user can drag. Also called mini player | `MiniPlayerView` |
| Docked bar | The minimized player in the tab bar, for audio only and the TOS player | `MiniPlayerBar` |
| Account tab | Account, History, Watch later, Liked, Playlists, Favorites, Channels, Settings | `AccountView` |

## Playback

| Term | Meaning | In code |
|---|---|---|
| AVPlayer path | The normal way to play: find a stream URL, give it to AVPlayer | `PlaybackViewModel` |
| TOS player | YouTube's own embed in a web view; the last resort for one video. TOS: terms of service | `TOSPlayerViewModel` |
| Stream source | One way to get a playable URL. Not "playback method" | `StreamSource` |
| Pipeline | Runs the stream sources in order within a time budget | `ResolutionPipeline` |
| Legacy tail | The old hand-written cascade after the pipeline. Do not extend it | `exhaustiveRetry` |
| Client | The app we claim to be to YouTube: WEB, iOS, TVHTML5, MWEB, VisionOS and others. Each has its own sign-in rules | `InnerTubeClients` |
| Client config | Client versions, source order and budget, fetched at launch | `ClientConfig`, `config/client-config.json` |
| PoToken, BotGuard | The token YouTube wants for some streams, and the challenge that produces it | `BotGuardClient`, `BotGuardWebViewRunner` |
| Quality cap | The highest quality allowed; lower on cellular. Not applied in the TOS player | `PlaybackQualityManager` |
| Audio only | Plays without the picture; docks to the tab bar and never uses PiP | `PlaybackViewModel+AudioOnly` |
| Queue | Videos the user lined up, separate from Up next | `CurrentQueueStore` |
| Segment | A timed part of a video from SponsorBlock: sponsor, intro and so on | `SponsorBlockDecisionEngine` |
| DeArrow | Community titles and thumbnails that replace clickbait | `deArrowEnabled` |

## Feeds and accounts

| Term | Meaning | In code |
|---|---|---|
| Feed | A list of videos that loads more as you scroll | `BrowseViewModel` |
| Continuation | The token that asks YouTube for the next page | `nextPageToken` |
| Shelf | A titled group in YouTube's home, with its own continuation | `HomeShelves` |
| Home feed | The account's YouTube home, shown in Featured when signed in | `HomeFeed`, `FeedOrder` |
| Recommendation loop | Related videos of related videos, for signed-out Featured | `RecommendationLoop` |
| Short | A vertical short video. Filtered out everywhere | `isShort` |
| Unwatchable | Members-only videos, movies and shows. Hidden everywhere | `InnerTubeAPI+Unwatchable` |
| Favorites | Videos starred on this phone. Not YouTube's "Liked" | `LocalFavoritesStore` |
| Local subscription | A channel followed on this phone, without an account | `LocalSubscriptionStore` |
| Watch state | How far the user got in one video | `VideoStateStore` |
| Watch history | The videos already watched, on the phone or the account | `LocalWatchHistoryStore`, `WatchtimeTracker` |

## Tests

| Term | Meaning | In code |
|---|---|---|
| Smoke suite | UI tests that need no network or account | `ClassicShellSmokeUITests` |
| Live suite | UI tests against the real YouTube | the other suites in `SmartTubeApp/UITests/` |
| QA driver | Scripts that tap through the installed app and take screenshots | `scripts/qa/drive.sh` |
