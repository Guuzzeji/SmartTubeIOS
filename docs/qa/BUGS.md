# QA bug tracker (MVP pass, started 2026-12-23)

Single source of truth for the QA swarm. The leader session owns status changes
from `fixing` onward; explorers and auditors only *add* rows and attach evidence.

## Severity
- **P0** crash, data loss, cannot play video, cannot sign in.
- **P1** feature broken or missing for a usable YouTube client (e.g. subscribe state wrong, feed empty, control does nothing).
- **P2** UX defect: padding/spacing, truncation, animation glitch, wrong state shown briefly, slow load that feels broken.
- **P3** polish, nice to have.

## Status lifecycle
`open` → `fixing:<agent>` → `fixed:<sha>` → `verified` (or `reopened` / `wontfix:<reason>`).

## Row format
```
| QA-### | P# | area | one-line symptom | repro (launch args, taps) | evidence path | status |
```
Evidence lives under `/tmp/qa-out/<agent>/…` (png, txt tree, mp4). Paste the exact path.
Areas: feeds, search, watch, player, miniplayer, channel, playlist, account, signin, settings, perf, a11y.

## Bugs

| ID | Sev | Area | Symptom | Repro | Evidence | Status |
|---|---|---|---|---|---|---|
| QA-001 | P1 | channel | Subscribed channels show "Subscribe" when signed in; subscription state not read from account | sign in, open any subscribed channel | reported by user | fixed:uncommitted |
| QA-002 | P2 | a11y | Tab bar buttons expose no `tab.*` accessibility identifiers (only labels); repo UI tests that use `AccessibilityID.Tab` cannot find tabs | launch, dump tree | /tmp/qa-out/tree-search.txt | fixed:uncommitted |
| QA-003 | P1 | search | Failed search renders "No Results for X" (vm.error never read), no retry | airplane-mode or server error after submit | auditor-ui SearchView.swift:33 | fixed:uncommitted |
| QA-004 | P1 | channel | Subscribe button hidden (opacity 0, disabled) when account-subscriptions fetch fails or is slow; loadIfNeeded swallows error with try? | sign in, open channel while FEsubscriptions fails | auditor-ui ChannelView SubscribeButton.isReady | fixed:uncommitted |
| QA-005 | P1 | channel | Subscribe/unsubscribe failure is silent (catch only logs); button keeps old state | sign in, toggle subscribe with request failing | auditor-ui ChannelView SubscribeButton.toggle | fixed:uncommitted |
| QA-006 | P2 | playlist | Remove from Watch later only marks membership store; row stays in PlaylistView / Watch later section until pull-to-refresh | Watch later list, card menu Remove | auditor-ui VideoRow.swift:206 | no-change-needed (already fixed in 09e9fb5; test added) |
| QA-007 | P2 | playlist,channel | Load errors swallowed: PlaylistView shows "This playlist is empty", ChannelView "No videos yet", ChannelViewModel.loadPlaylists turns failure into [] and never retries, ChannelListView ignores vm.error | open with failing network | auditor-ui PlaylistView.swift:23, ChannelView ~236, SearchViewModel.swift:217, ChannelListView | fixed:uncommitted |
| QA-008 | P2 | feeds | Feed error state says "pull to retry" but has no button; failed loadMore stops silently with no footer | feed with failing network | auditor-ui BrowseFeedList.swift:22 | fixed:uncommitted |
| QA-009 | P2 | signin | If beginSignIn fails the sheet stays on the spinner (alert Cancel only clears error); swiping sheet down does not cancel device-code polling | kill network, tap Sign in | auditor-ui SignInView.swift:23 | open |
| QA-010 | P2 | watch | Save-to-playlist failure ignored on watch page (onFinished {_ in}); dismisses as if success | watch page Save with failing request | auditor-ui WatchView PlaylistPickerSheet | fixed:uncommitted |
| QA-011 | P2 | feeds | No success feedback for Save to Watch later / Add to playlist; menu offers "Save to Watch later" even when already saved though WatchLaterMembershipStore knows | card menu | auditor-ui VideoRow.swift:~190 | fixed:uncommitted |
| QA-012 | P2 | watch | Comments load failure shows "No comments yet" with no retry | open comments with failing network | auditor-ui CommentsListView ~19, CommentsController | fixed:uncommitted |
| QA-013 | P3 | a11y | AccountSwitcher account rows and "Sign out of this account" have no accessibility identifiers; many ids are literals outside AccessibilityID | dump tree | auditor-ui AccountSwitcherView | fixed:uncommitted |
| QA-014 | P3 | popular | PopularView caches 4 BrowseViewModels that never reload on sign-in/out or account switch | sign in while on Popular | auditor-ui PopularView.swift | fixing:fixer-feeds-ux |
| QA-015 | P3 | feeds | VideoRow "..." menu hit target 32x32 (< 44pt) | tap near edge of button | auditor-ui VideoRow.swift:~108 | fixed:uncommitted |
| QA-016 | P2 | ux | Spacing inconsistencies: card gap 32 (feeds) vs 28 (ChannelView, Search results, Up next); scroller top padding 8 vs 12 (WatchView); SignInView side margin 24 vs 16 elsewhere; ChannelPlaylistRow thumb 160x90 vs 140 in VideoRowLabel; corner radius 12 as four separate literals | compare screens | auditor-ui spacing table | open |
| QA-017 | P3 | watch | Up next first-card highlight after video end is full-bleed with bottom-only padding (lopsided) | let a video end with autoplay off | auditor-ui WatchView.swift:~282 | open |
| QA-018 | P2 | watch | Comments: when a later page fails the hasMore spinner spins forever (.task(id: comments.count) never refires) | scroll comments with failing network | fixer-states report | open |
| QA-019 | P3 | player | TOS player CommentsOverlayView gets only comments+isLoading; failure shows empty, no retry | TOS fallback video, open comments offline | fixer-states report | open |
| QA-020 | P3 | search | Later search page failure with results showing: no footer, paging stops silently | search, scroll, fail network | fixer-states report | fixing:fixer-search |
| QA-021 | P2 | perf | PlaylistView / PopularView / ChannelView build view models in State(initialValue:) on every init; notification observer tasks (`guard let self else { continue }`) never end → leaked tasks | code | PERF-AUDIT small items | fixing:fixer-feeds-ux |
| QA-022 | P3 | feeds | Watch later saved via PlaylistPickerSheet stores setVideoId nil so it cannot be undone from a card menu; ToastModifier uses literal id "player.toast" | save via picker then try Remove | fixer-feedback report | open |
| QA-023 | P1 | account | Account > Channels list incomplete: built from fetchSubscribedChannels() (TV /guide returns 0, falls back to first FEsubscriptions page = only channels with recent uploads, keyed by @handle); also does not update after subscribe/unsubscribe until refresh. Android builds it from FEsubscriptions tvSecondaryNavSectionRenderer.tabs | sign in, Account > Channels, compare with YouTube | fixer-channel report | open |
| QA-024 | P3 | perf | Watch page makes a second TV /next per channel per appearance for the subscribe state (fetchNextInfo already fetches /next); pass the flag through NextInfo | watch page signed in | fixer-channel report | open |
| QA-025 | P3 | channel | Channel header can show "Subscribe" then flip to "Subscribed" once the Videos tab loads (state from list first, then /next) | signed in, open subscribed channel | fixer-channel report | open |
| QA-026 | P1 | search | Typing in the Search field never shows the suggestions list (history matches plus API suggestions); the Recent/Browse view stays on screen while typing | signed out, Search tab, tap field, type 'taylor sw' or 'mus', wait 3s, field is focused with keyboard up. Browse+Recent still shown, history not filtered. Reproduced 3x (ExplorerFeedsDriver testSuggestions, testSuggestions2, testSearchTyping) | /tmp/qa-out/explorer-feeds/u1-suggestions.png, /tmp/qa-out/explorer-feeds/v2.png | fixing:fixer-search |
| QA-027 | P2 | search | No way back to Browse/Recent after a search: the clear (x) button empties the query but the old results stay under an empty field, and re-tapping the Search tab does nothing | signed out, Search, tap tile 'Gaming', results load; tap x in field (stale results stay, field empty) or leave and re-tap Search tab (still results) | /tmp/qa-out/explorer-feeds/k3-after-clear.png, /tmp/qa-out/explorer-feeds/n2-retap-search.png | fixing:fixer-search |
| QA-028 | P2 | feeds | Short vertical video (0:16, 'How many of these hidden clothing items have you found in GTA 6?', id _SZeMeVJtdQ) appears in Featured and Popular > Gaming though the app is videos-only, no Shorts | signed out, launch, Featured card 2; also Popular, swipe left once to Gaming, card 1 | /tmp/qa-out/explorer-feeds/f1-featured.png, /tmp/qa-out/explorer-feeds/pop-page1.png | fixing:fixer-feeds-ux |
| QA-029 | P2 | feeds | Popular tab shows the title 'Music' with no visible category control or page indicator; the only way to reach Gaming/Live/Sports is an undiscoverable horizontal swipe, and the tab label says Popular | signed out, tap Popular tab, screen title reads 'Music'; no picker/dots/chips in tree | /tmp/qa-out/explorer-feeds/f2-popular.png, /tmp/qa-out/explorer-feeds/f2-popular.txt | fixing:fixer-feeds-ux |
| QA-030 | P3 | feeds | Featured and Popular (Music) overlap: both start with the same video (oR30PyN0CPg) and Featured shares more items with Gaming/Subscriptions (_SZeMeVJtdQ, vCSXGgZgC1g, ZOfbixoufTU). Not full duplicates | signed out, compare first cards of Featured, Popular, Subscriptions | /tmp/qa-out/explorer-feeds/f1-featured.png, /tmp/qa-out/explorer-feeds/f2-popular.png | open |
| QA-031 | P2 | search | Recent-entry remove (x) hit target is 9.7x9.7pt (tree frame) and the field Clear (x) is 19.7x19pt; both far under 44pt | signed out, Search, dump tree; 'Remove <q> from history' frame 9.7pt, 'Clear search' 19.7pt | /tmp/qa-out/explorer-feeds/k0.txt, /tmp/qa-out/explorer-feeds/s1-results.txt | fixing:fixer-search |
| QA-032 | P3 | a11y | Card avatar button has no accessibility label (only identifier video.card.<id>); channel header controls all expose identifier 'channel.header' so channel.followButton/channel.sponsorBlockButton ids from the matrix do not exist | dump tree on Featured and on a channel page | /tmp/qa-out/explorer-feeds/c1-channel.txt, /tmp/qa-out/explorer-feeds/s1-results.txt | open |
| QA-033 | P3 | search | Filter sheet at medium detent: floating Reset overlaps the 'Anytime'/'Last hour' rows and 'Last hour' is clipped under the sheet bottom, a tap on it did not select it (chip never appeared) | Search 'cats', open filter, pick View count, tap 'Last hour', Apply: only 'View count' chip | /tmp/qa-out/explorer-feeds/l1-filter-chosen.png, /tmp/qa-out/explorer-feeds/l2-applied.png | fixing:fixer-search |
| QA-034 | P3 | feeds | After scrolling, tapping the Featured tab once only expands the minimized tab bar; scroll-to-top needs a second tap | signed out, Featured, swipe up x4, tap Featured tab once (no scroll), tap again (top) | /tmp/qa-out/explorer-feeds/w2-after-1st-tap.png, /tmp/qa-out/explorer-feeds/w3-after-2nd-tap.png | fixing:fixer-feeds-ux |
| QA-035 | P3 | feeds | Card metadata line truncates the views count mid-word ('Emi Blue and Psycodelia Music 1 . 20.0M vie...'); playlist rows wrap with an orphan leading bullet ('. Dec 11') | Popular > Music card 2; Nintendo channel > Playlists > first playlist | /tmp/qa-out/explorer-feeds/f2-popular.png, /tmp/qa-out/explorer-feeds/y3-playlist.png | fixing:fixer-feeds-ux |
| QA-036 | P3 | playlist | Playlist page has no header (playlist title only as nav title; no owner, video count, or Play all) | Account > Channels > Nintendo > Playlists > first playlist | /tmp/qa-out/explorer-feeds/y3-playlist.png | open |

## Perf / networking findings
(Separate table: measurements, not defects.)

| ID | Screen | Metric | Cold | Warm | Notes | Status |
|---|---|---|---|---|---|---|
