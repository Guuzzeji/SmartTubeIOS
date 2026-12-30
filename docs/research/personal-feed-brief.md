# Featured: a personal feed that stays personal

* **Author:** Guuzzeji
* **Date:** 2026-12-29 (revision 3, adds turns between interests)
* **Status:** Step 1 built (home feed and ordering). Steps 2 to 4 are not.
* **Evidence:** [smarttube-home-feed.md](smarttube-home-feed.md)

## Overview

UncTube is an iPhone YouTube client. Its first tab, Featured, shows recommended videos in one vertical list.
For signed-in users, every video in Featured should come from a source tied to their account. It must not turn
generic as they scroll. The phone sets the order, so creators and topics are spread out.

## Problem

- **It drifts away from the user.** In a 508-video scroll of today's feed, 37 videos were in the account's YouTube home. Of the videos after 200, almost none were.
- **Why:** each page adds videos related to random videos already shown, requested without the login. When that runs out, the feed searches for "popular" and "viral videos".
- **It repeats at the top.** In the first 100 videos, up to 8 of any 10 shared one topic.

## Goals

- **Personal first.** Every signed-in Featured video comes from YouTube home, from videos related to ones the user watched, or from their subscriptions.
- No random choice, and no generic search.
- The same creator does not appear again within 6 videos when avoidable.
- One evening of a single interest does not take over the feed: at most 3 of any 10 videos from one interest when avoidable.
- In the first 100 videos, at most 4 of any 10 share a topic, using the keyword count in the research doc.
- The user can switch off the mixing and the boost, and can hide channels, words and watched videos.

## Non-goals

- Our own model of taste. YouTube picks from the signals it has, and the app chooses which signals to ask about.
- The web home feed, which needs a cookie sign-in.
- Changing signed-out Featured or the source of Up next. `RecommendationLoop` stays for both.
- Telling YouTube about hidden videos. Only 41 of 618 home tiles carried the token this needs.

## Where videos come from

A "shelf" is a titled row in YouTube's TV home feed.

1. **Home.** The "Recommended" shelf (about 100 videos), then the first videos of the other shelves, then more from each shelf. 281 different videos in the test.
2. **Because you watched.** Videos related to ones in the account's YouTube history, requested with the login. The interests take turns: one watched video from each, newest first, then the next round. 29 watched videos, spread over the newest 145, added 291 videos that home did not have.
3. **Subscriptions.** New uploads. The first page added 22.

Take 3 videos from home, then 1 from sources 2 and 3 in turn. When home runs out, continue with source 2, further back in the history.
Seeds are only videos the user watched, never videos the feed showed, so a topic cannot feed itself.
When the history runs out, show "You're all caught up" with a Refresh button.

If "Recommended" is missing, use the other shelves in order. If home is empty, use sources 2 and 3. If a page fails, show the existing retry.

## What step 1 does differently

- **No interest groups yet.** At most 3 of any 10 videos have similar titles, when avoidable. Groups come with the watch history in step 2.
- **Similarity averages word vectors.** The sentence model is not on every device.
- **No boost yet**, and the feed ends when home does, after 250 to 320 videos.

## Interests

An interest is a group of watched and home videos with similar titles. The phone builds the groups with the same title similarity as the ordering. They have no names and are not shown.

- **Starting videos take turns.** Eight videos watched in one evening on one subject count as one turn, not eight.
- **The boost takes turns.** It uses the newest watched video of 3 different interests, not simply the last 3 watched.
- **The feed has a limit.** At most 3 of any 10 videos from one interest, unless nothing else is available.

"Mix up creators and topics" controls the turns and the limit. With it off, starting videos go newest first.

## Order

Look at the next 60 videos in source order. Give each a cost and show the lowest. On a tie, the earlier video wins.

`cost = place in YouTube's order + 30 x similarity to the last 8 shown (newer count more) - 20 x similarity to the boost videos + 100 if the creator is in the last 6 + 60 if the interest already has 3 of the last 9`

- The windows carry over between pages and sources. If every candidate breaks a rule, the lowest cost still wins, so the feed never stalls.
- A creator is matched by channel ID when present, otherwise by name. 214 of 216 Recommended tiles had no ID.
- Similarity uses Apple's on-device `NLEmbedding`, passed in from the UI package because Core is Foundation-only. Titles it cannot handle use shared title words.
- The first videos show at once, ordered within what has loaded. Videos on screen never move.
- The current limit of 2 videos per channel per page does not apply to this feed.
- Repeats are removed within the current feed only. The automatic refresh waits 3 hours instead of 15 minutes.

## Watched videos

- The account's YouTube history is the main source. It belongs to one account, and it covers the user's other devices.
- Watching in UncTube adds to it. Two videos played for about 75 seconds each were at the top of the account's history when it was read a few minutes later.
- Watches in this app are added when `WatchtimeTracker` shows real viewing, tagged with the account. An opened or failed video does not count.
- With history off, there is no boost and no "because you watched".
- **To fix:** "Hide watched videos" has no effect in Featured today, because the feed never receives the setting. Finished videos also lose their saved state.

## Settings and filters

- **Switches:** "Mix up creators and topics", "More like what I watched", "Hide watched videos" (Featured only, as its label says today).
- **Hide channel** (video menu, undo list in Settings) removes its videos at once. **Hide words** matches whole words or phrases in YouTube's title and in the title shown.
- Channel and word filters apply to Featured, Popular and Up next in both players, including autoplay. They do not apply to Search, Subscriptions, History or playlists, so the existing hide message cannot be used as it is.

## Order of work

1. Read TV shelves and keep their page tokens apart. Home feed with the ordering.
2. "Because you watched" and subscriptions, with watched videos fixed.
3. Filters and settings.
4. Promotion, after it works on a real iPhone: "YouTube picks the videos. You choose the mix and hide what you don't want." Say that sorting and filters run on the phone.

Each step gets its own plan.

## Alternatives weighed

- **Keep the random related-video loop.** Rejected: it drifts away from the account.
- **Home only.** Rejected: it ends at about 281 videos, and videos 101 to 200 bunch topics because whole shelves share one.
- **Boost from local history only.** Rejected: it misses other devices and mixes accounts.
- **Web home feed.** Rejected: cookie sign-in is a larger security risk.
- **Sliders instead of switches.** Rejected: users cannot tell what a value changes.

## Risks and open questions

- One account was tested. The weights were not tuned.
- Topics still bunch in the middle: up to 6 of any 10 in videos 101 to 200, counted by keyword. Turns did not fix this. The groups are rough: a topic can be split over several groups, and unrelated videos can share one.
- Watches were checked with two videos in one session, on a simulator, with the main player. The fallback player was not checked.
- `NLEmbedding` speed on an iPhone and its use for other languages were not measured.
- "Because you watched" costs one request per watched video.
