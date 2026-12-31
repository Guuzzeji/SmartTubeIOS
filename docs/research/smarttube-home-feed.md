> status: research reference, 2026-12-29. Tested once with a signed-in account; see "Signed-in test".

# How SmartTube loads YouTube's home feed, and a Featured page built from it

Sources: [MediaServiceCore](https://github.com/yuliskov/MediaServiceCore) at `8df99e6f` and
[SmartTube](https://github.com/yuliskov/SmartTube) at `a4e27f4b`.

## How SmartTube pages the feed

YouTube picks and orders the videos. SmartTube has no recommendation logic of its own.

1. **First request.** `POST /browse` with the TV client and `browseId: "default"` (`BrowseApiHelper.HOME_TV`). We send `FEwhat_to_watch`.
2. **Reply.** A `sectionListRenderer` holding several `shelfRenderer` rows. Each row has a title and a list of `tileRenderer` videos.
3. **Two kinds of page token.**
   - The page token, `sectionListRenderer.continuations`, returns more rows.
   - Each row's token, `horizontalListRenderer.continuations`, returns more videos for that row.
4. **More rows.** `emitGroupsPartial` in `YouTubeContentService` follows the page token in a loop, up to 50 pages, without waiting for the user to scroll.
5. **More videos in a row.** Loaded when the user reaches the end of the row, or at once if the row has fewer than 5 videos (10 with a scaled-down UI).
6. **The feed restarts.** A comment added on 2026-12-16 (commit `95a0ee1e`) says the home feed is endless: after the last page, the token points to the start of a refreshed feed. SmartTube stops when the first row title of a page matches the first page again after having changed.
7. **Cleanup.** It drops rows by title (news, some sports, some promotions), skips promo shelves, and skips duplicate videos inside a row. Hiding Shorts, watched videos and mixes is optional.
8. **Refresh.** Home reloads on return if it is more than 3 hours old.

## What our app did differently

Before signed-in Featured moved to `HomeFeed`.

| Step | SmartTube | UncTube before |
|---|---|---|
| Rows | Reads `shelfRenderer`, keeps titles | `parseVideoGroupRows` reads only the web `richShelfRenderer`, then falls back to one flat list |
| Page token | Keeps page and row tokens apart | One variable; a later row token overwrites the page token |
| Next page | YouTube's next rows | Related videos of 8 random shown videos |
| Related videos | Not used for home | `fetchNextInfo` gets them from a request without the login |
| Creator limit | None | 2 per page, reset on every page |

Shown videos become seeds for later pages, so one topic can keep feeding itself.
This matches the reported problem: one Christmas music video leads to several more.

## Signed-in test (2026-12-29)

One account, two runs about a minute apart, temporary read-only code (removed).

- **Personalized home works** with our existing sign-in. `default` and `FEwhat_to_watch` returned nearly the same videos (126 shared of about 130), so the browse ID does not matter.
- **Size:** 8 pages, 29 rows with content, about 130 different videos.
- **The page token is not endless.** Both runs ended after page 8 with no token and no restart, unlike the comment in SmartTube's code.
- **Row tokens add more.** Up to 2 further pages per row took one run from 126 to 263 different videos. 7 rows that returned videos still had more.
- **A refresh brings new videos.** 54 of the 126 videos in the second run were not in the first.
- **Rows overlap in topic.** 5 of the 29 rows were mostly about the same topic.

Spread over the first 80 videos of run 1 (run 2 was within 1, or 2 for rows in order):

| Order | Creator repeated within 6 videos | Most videos of the top topic in any 10 |
|---|---|---|
| Today's Featured | 9 | 3 |
| Home rows in order | 16 | 10 |
| One video per row in turn | 12 | 8 |
| Turns, 6-video creator gap, 3 pages loaded ahead | 0 | 6 |
| Turns, 6-video creator gap, all 8 pages loaded first | 0 | 5 |

Topics were counted with a keyword list, so those numbers are rough. Today's Featured was
measured over its first 147 videos only, so drift further down was not tested.

### Recommended shelf only

Same account and day: 8 rounds within a few minutes. Each round requested home, then followed only
the "Recommended" shelf's token.

- **It ends.** Every round stopped after 10 loads, at 101 to 104 different videos, in about 3 seconds.
- **Refreshing right away runs dry.** New videos per round: 104, 28, 22, 26, 9, 7, 11, 11 (218 in total). Refreshing hours later was not tested.
- **Creators are well spread without any mixing.** In the first 80 videos, a creator repeated within 6 videos 0 to 3 times, against 9 for today's Featured.
- **Topics still cluster somewhat.** The top topic filled 4 to 7 of any 10 videos, against 3 for today's Featured (same rough keyword count).

### Reordering on the phone

Offline test on the 8 captured Recommended runs. Each step picks from the next 30 videos in YouTube's
order. A video is pushed back if its title is similar to the last 8 shown, or its creator was in the last 6.

| Order | Creator repeated within 6 (first 80) | Most videos of the top topic in any 10 |
|---|---|---|
| YouTube's order | 0 to 3 | 4 to 7 |
| Creator gap only | 0 | 4 to 7 |
| Plus shared title words | 0 | 4 to 6 |
| Plus Apple's text similarity (`NLEmbedding`) | 0 | 3 to 4 |

- With the other home shelves added after Recommended, text similarity gave 0 repeats and 4 in any 10.
- A video moved about 9 places on average, so YouTube's ranking still mostly holds.
- Preparing the embeddings for 321 titles took 1.6 seconds on the Mac. iPhone speed was not measured.
- `NLEmbedding` is built into iOS and runs on the device. The test used its English model, so other languages may spread less well.
- The weights were not tuned, and one account was tested.

### Boost from recent watches

Offline test on the same 8 runs, 24 cases per row, with 3 sampled titles standing in for the last 3 watched videos.
Boost 0 is the ordering above; a boost of 20 can move a video up by at most 20 places.

| Last 3 watched | Boost | 10 most similar videos move up | Creator repeats | Top topic in any 10, worst case |
|---|---|---|---|---|
| Mixed topics | 20 | 8 places | 0 | 4 |
| All the top topic | 20 | 12 places | 0 | 5 |
| All the top topic | 80 | 34 places | 0 | 5 |

The spread rules still hold with the boost. `LocalWatchHistoryStore` already keeps the watched videos on
the device. Its header says YouTube does not reliably credit playback in this app to the account, so
YouTube may not learn from videos watched here. The store records a video when it starts, so a video
opened by mistake also counts.

### Deep test: how personal is the feed?

Same account, later that evening. Today's Featured was scrolled to 508 videos, and every home shelf was followed to its end.

- **Today's feed drifts away from the account.** Videos also found in the YouTube home, per 100: 23, 10, 2, 2, 0.
- **Home holds 281 different videos** in total: 128 at first, the rest from row tokens. All rows ended.
- **Related videos differ with the login.** For the 5 newest videos in the account's YouTube history, signed-in and signed-out lists shared 1 to 8 videos. Signed-in lists had 30 videos each, signed-out lists 19 or 20.
- **Signed-in related videos are more familiar.** 58% came from creators already in the account's home, subscriptions or history, against 23% signed out and 13% for today's feed.
- **They add supply.** The 5 seeds added 22, 9, 7, 22 and 9 videos not in home. The first subscriptions page added 22.
- **Feedback tokens are rare:** 41 of 618 home tiles.

Spread, with ordering and a boost from the 3 newest history videos. "Topic" is the highest keyword count in any 10 videos, over two topics.

| Feed | Videos | Creator repeated within 6 | Topic |
|---|---|---|---|
| Today | 1-100 | 6 | 8 |
| Today | 101-200 | 0 | 4 |
| Home only | 1-100 | 0 | 4 |
| Home only | 101-200 | 0 | 6 |
| Home 3 : related and subscriptions 1 | 1-100 | 0 | 4 |
| Home 3 : related and subscriptions 1 | 101-200 | 0 | 6 |
| Home 3 : related and subscriptions 1 | 201-300 | 0 | 4 |

Today's topic repeats were worst at the top, not further down. Further down, the feed is spread out but no longer personal.

### Do watches in the app reach YouTube?

Yes, in one test. Two videos played in the app for about 75 seconds each. The app sent its reports after 30 seconds. A few minutes later both were first and second in the account's own history (`FEhistory`), with progress.

The History screen is not proof: it lists the phone's own entries first (`BrowseViewModel`, `case .history`). Videos opened from a link are stored there without a title, so the screen shows their ID.

### Older history and turns between interests

- 12 history pages held 169 videos, and more followed.
- 29 watched videos, spread over the newest 145, added 291 videos not in home. The newer half added 178, the older half 113.
- 69% of the related videos came from creators already in the account's home, subscriptions or history.

An interest is a group of videos with similar titles, grouped offline. To imitate one evening on one subject, the 8 newest watched videos were set to one interest.
The figure is the most videos from that interest in any 10.

| Design | 1-100 | 101-200 | 201-300 |
|---|---|---|---|
| Newest watched videos as starting points | 8 | 6 | 6 |
| Interests take turns as starting points | 8 | 6 | 5 |
| Turns for starting points and boost, plus a limit of 3 in 10 | 3 | 3 | 3 |

Turns for starting points alone changed little, because 29% of home was already in that interest. The limit does most of the work.
The same grouping sets the limit and measures it, so the result is flattering. The separate keyword count still reached 6 of 10 in videos 101 to 200.
A limit of 2 was worse later on (up to 7), because videos held back pile up.

### Step 1 as built

The app itself on a signed-in simulator, scrolled from the first video to the end message. Debug build, three runs in one evening.

| Similarity | Videos | First videos | Creator repeated within 6 | Topic, 1-100 | Topic, 101-200 | Topic, after 200 |
|---|---|---|---|---|---|---|
| Shared words only | 296 | 1.9 s | 0 | 6 | 7 | 6 |
| Word vectors | 318 | 2.7 s | 0 | 5 | 4 | 5 |
| Word vectors, faster ordering | 247 | 1.8 s | 0 | 4 | 5 | 4 |

- **`NLEmbedding`'s sentence model is missing on the simulator**, so the first run compared shared words. The app averages the word model's vectors instead.
- **Interests are not grouped yet.** A video waits when 3 of the last 9 have titles like its own. Offline, that spread topics about as well as groups.
- **Videos are ranked by their place in the whole feed.** Ranked by place in the queue, similar videos piled up at the end: 10 of the last 10, against 6.
- The feed changes between runs, so the last two rows do not show that the faster ordering spreads topics better.

## Proposal

See [personal-feed-brief.md](personal-feed-brief.md).
