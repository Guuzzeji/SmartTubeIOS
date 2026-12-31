# Step 1: Featured from your YouTube home, ordered on the phone

**Result:** signed in, Featured shows only videos from your YouTube home, spread out by creator and interest. It ends with "You're all caught up" instead of generic searches. Signed-out Featured, Popular and Up next stay as they are.

**Not in this step:** the boost, "because you watched" and subscriptions, and the "Hide watched" fix (step 2). Filters and new switches (step 3). Until step 2, the feed ends after about 280 videos.

## Build
1. **Branch.** Create `feat/personal-home-feed` from `master`, not from `ci/release-channels`. Bring over the research doc and the brief, move the brief to `docs/research/`, and copy this plan to `docs/superpowers/plans/`. Leave the review report uncommitted.
2. **Read the TV shelves.** New `InnerTubeAPI+HomeShelves.swift` returns each shelf with its title and its own token, plus a separate page token. It reuses `parseVideoGroup` for each shelf, and the depth limit of 16 stays.
3. **Load in order.** New `HomeFeed` in Core: "Recommended" to its end, then the first videos of the other shelves, then more from each shelf. If "Recommended" is missing, it uses the other shelves in order.
4. **Order the videos.** New `FeedOrder` in Core, a plain function with the brief's cost formula, minus the boost: look 60 ahead, spread similar titles, keep a creator 6 apart, and allow at most 3 of any 10 from one interest.
5. **Match creators** by channel ID, or by name when there is none.
6. **Compare titles.** `NLEmbedding` runs off the main thread in the `SmartTubeIOS` target and is passed into Core, which stays Foundation-only. Titles it can't handle use shared words.
7. **Connect it.** `BrowseViewModel` uses `HomeFeed` when signed in. The related-video loop, the limit of 2 per channel and the search fallback no longer apply there. An empty home still falls back to today's signed-out feed.
8. **Show it.** The first videos appear before all shelves have loaded, and videos on screen never move. Add the end message with a Refresh button. A failed page keeps the current retry.
9. **Refresh less.** Signed-in Featured refreshes itself after 3 hours instead of 15 minutes. All new numbers go in `FeedTuning`.

## Check
- **Unit tests** with made-up data: shelf and page tokens stay apart, missing "Recommended", no repeats, creator gap, interest limit, no stall when every video breaks a rule, no-ID creators, language fallback, end of feed, failed page.
- **Replace** the three signed-in tests in `FeaturedShapingTests` that cover the old loop. Keep the signed-out ones.
- **Full checks:** format, secrets, doc links, build and all unit tests. `just` and SwiftLint aren't installed here, so I run the commands directly and lint runs in CI.
- **Real feed** on the signed-in simulator: scroll to the end, and record time to first video, creator repeats and topics in any 10. This also shows whether the interest groups make sense.
- **Pass mark, first 100 videos:** no creator again within 6, at most 4 of any 10 on one topic, and every video from your home.

## Please note
- The app's new ID (`com.void.unctube.app`) isn't on that simulator, so I would sign it in to your account through Safari, which is already signed in to Google. I won't type a password.
- Videos 101 to 200 may still bunch up to 6 of 10 on one topic. If they do, I report it rather than tune until the numbers look good.
- I commit to the new branch as I go. I won't push or open a pull request until you ask.
