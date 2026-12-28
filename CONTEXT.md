# Domain glossary

One line per term, with rejected synonyms in parens where a wrong word has been used before.
Naming a new module after a concept not listed here requires adding the term in the same PR
(`docs/README.md`).

## Domain terms

- **Video** — a single YouTube video, the base content unit.
- **Short** — *removed* (ADR-0010): vertical short-form videos are filtered out of every feed;
  only `isShort` and the link parser still know the word.
- **Unwatchable video** — a members-only upload, YouTube movie or show, or paid-channel title.
  `InnerTubeAPI+Unwatchable.swift` hides them from every list by badge and type, never by title.
- **Feed / Continuation** — a tab's flat list of videos (Featured, Popular, Subscriptions,
  Search results, …) is a *feed*; the pagination token to fetch more of it is a *continuation*.
- **Tab** — one of the five shell tabs: Featured, Popular, Subscriptions, Account, Search.
- **Account tab** — the 2011 "More" tab: account header (tap to switch accounts or brand
  channels), History, Watch later, Liked, Playlists, Favorites, Channels, and the Settings gear.
- **Favorites** — device-only starred videos (`LocalFavoritesStore`), independent of any Google
  account. *Rejected*: "likes" (that is the YouTube Liked playlist).
- **Watch page** — the portrait screen with the 16:9 player pinned on top and the video's info,
  Up next and Comments below (`WatchView`).
- **Stream source / Stream method** — one way of resolving a playable URL for a video (e.g. iOS
  HLS, DASH composition, embed, yt-dlp-style, n-descrambled). *Rejected*: "playback method",
  "fallback path" — both blur the distinction between a method and the cascade that orders them.
- **StreamSource pipeline** — `ResolutionPipeline` running an ordered `[any StreamSource]`
  (visionos, mweb, websafari, tvembedded, webview-hls) within a time budget, last winner first;
  tried before the legacy cascade.
- **ClientConfig** — the remotely fetched, validated client versions, user agents, source order
  and budget (`config/client-config.json`), falling back to bundled defaults.
- **Client profile** — an InnerTube client context: WEB, iOS, TVHTML5, MWEB, Android, AndroidVR,
  VisionOS, WebSafari, WebCreator. Each has its own auth rules, API key, and available fields.
- **PoToken / BotGuard** — the proof-of-origin token YouTube requires for some playback requests,
  and the JS-challenge-solving pipeline (`BotGuardWebViewRunner`, `BotGuardClient`) that obtains it.
- **TOS player** — the WKWebView-hosted YouTube IFrame embed player (`TOSPlayerViewModel`), the
  per-video last resort once AVPlayer's sources are exhausted (ADR-0010; it was the default
  under ADR-0006). "TOS" = terms-of-service-compliant (YouTube's own player).
- **AVPlayer path** — the default playback path: resolve a raw stream URL, hand it to AVPlayer.
- **Shorts embed player** — *removed* with Shorts.
- **Playback session** — planned (WS5, not yet implemented): one interface shared by the
  AVPlayer and TOS players so SponsorBlock/watch-history/Now-Playing wiring isn't doubled.
- **Player engine** — the underlying playback technology (AVPlayer vs. WKWebView/IFrame) as
  distinct from the view model that drives it.
- **Queue** — the ordered list of upcoming videos (`CurrentQueueStore`), independent of any one
  feed.
- **Watch state / Watch history / Watchtime reporting** — *watch state* is per-video playback
  position (`VideoStateStore`); *watch history* is the list of previously-watched videos reported
  to YouTube; *watchtime reporting* is the periodic InnerTube checkpoint call
  (`WatchtimeTracker`) that attributes viewing time to a signed-in account.
- **SponsorBlock segment / Skip decision** — a *segment* is a timestamped range from the
  SponsorBlock API (sponsor, intro, outro, …); a *skip decision* is what
  `SponsorBlockDecisionEngine.decide` returns for a given playback position (skip / show toast /
  do nothing).
- **DeArrow branding** — community-submitted alternative titles/thumbnails from the DeArrow API.
- **Local subscription** — a followed channel that doesn't require Google sign-in (as opposed to
  a YouTube-account subscription).
- **RSS feed** — *removed* as UI; `LocalSubscriptionFeedService` still builds the signed-out
  Subscriptions feed from local subscriptions.
- **Quality (ABR hint, cap, override)** — *ABR hint* nudges adaptive bitrate selection; a *cap*
  is a hard ceiling (e.g. "never above 1080p"); an *override* is a per-video manual quality pin.
  On cellular the cap is the "Quality on cellular" setting. None of these apply on the TOS path.
- **Audio track / Caption track** — a selectable dubbed-audio or subtitle track on a video.
- **Deep link / Pending action** — a *deep link* is an external entry point (share extension, Siri,
  URL scheme) that names a video/channel to open; a *pending action* is
  the queued intent (e.g. "open this video") waiting for the app to be ready to act on it.
- **Live suite / Smoke suite** — a *Live* UI-test suite hits real YouTube over the network; a
  *Smoke* suite is hermetic, safe to run on every PR (`ClassicShellSmokeUITests` so far).

## Architecture vocabulary

From the `improve-codebase-architecture` skill's `LANGUAGE.md` — use these exactly; never
substitute "component," "service," "API," or "boundary."

- **Module** — anything with an interface and an implementation (function, class, package, or a
  tier-spanning slice).
- **Interface** — everything a caller must know to use a module correctly: type signature, plus
  invariants, ordering constraints, error modes, required configuration, performance.
- **Seam** — a place where behaviour can be altered without editing in that place (Feathers).
- **Adapter** — a concrete thing that satisfies an interface at a seam.
- **Depth** — leverage at the interface: how much behaviour a caller gets per unit of interface
  they have to learn. Deep = small interface, large behaviour. Shallow = the opposite.
- **Leverage** — what callers get from depth: one implementation paying back across many call
  sites and tests.
- **Locality** — how close together the pieces someone needs to understand or change a behaviour
  live, versus scattered across the codebase.
