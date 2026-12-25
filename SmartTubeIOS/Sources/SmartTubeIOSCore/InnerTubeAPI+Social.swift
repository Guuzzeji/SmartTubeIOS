import Foundation
import os

private let tubeLog = Logger(subsystem: appSubsystem, category: "InnerTube")

// MARK: - Social interaction endpoints (like/dislike, next, comments)

extension InnerTubeAPI {

    // MARK: - Like / Dislike

    /// Sends a like for the given video (requires authentication).
    /// Mirrors Android's `LikeDislikePresenter` → `PostVideoAction.LIKE`.
    public func like(videoId: String) async throws {
        var body = makeBody(client: tvClientContext)
        body["target"] = ["videoId": videoId]
        _ = try await postTV(endpoint: "like/like", body: body)
    }

    /// Sends a dislike for the given video (requires authentication).
    /// Mirrors Android's `LikeDislikePresenter` → `PostVideoAction.DISLIKE`.
    public func dislike(videoId: String) async throws {
        var body = makeBody(client: tvClientContext)
        body["target"] = ["videoId": videoId]
        _ = try await postTV(endpoint: "like/dislike", body: body)
    }

    /// Removes any existing like or dislike for the given video (requires authentication).
    /// Mirrors Android's `LikeDislikePresenter` → `PostVideoAction.REMOVE_LIKE`.
    public func removeLike(videoId: String) async throws {
        var body = makeBody(client: tvClientContext)
        body["target"] = ["videoId": videoId]
        _ = try await postTV(endpoint: "like/removelike", body: body)
    }

    // MARK: - Subscribe / Unsubscribe

    /// Subscribes the signed-in account to a channel (requires authentication).
    /// `params` are the ones YouTube's own subscribe and unsubscribe buttons send.
    public func subscribe(channelId: String) async throws {
        var body = makeBody(client: tvClientContext)
        body["channelIds"] = [channelId]
        body["params"] = "EgIIAhgA"
        _ = try await postTV(endpoint: "subscription/subscribe", body: body)
    }

    /// Unsubscribes the signed-in account from a channel (requires authentication).
    public func unsubscribe(channelId: String) async throws {
        var body = makeBody(client: tvClientContext)
        body["channelIds"] = [channelId]
        body["params"] = "CgIIAhgA"
        _ = try await postTV(endpoint: "subscription/unsubscribe", body: body)
    }

    /// Whether the signed-in account subscribes to `channelId`, read from the subscribe
    /// button on one of its videos (TVHTML5 `/next`, where Android SmartTube reads it).
    /// `nil` when the response has no button for that channel.
    public func fetchIsSubscribed(channelId: String, videoId: String) async throws -> Bool? {
        guard authToken != nil else { return nil }
        var body = makeBody(client: tvClientContext)
        body["videoId"] = videoId
        return parseIsSubscribed(from: try await postTV(endpoint: "next", body: body), channelId: channelId)
    }

    /// The `subscribeButtonRenderer` or `videoOwnerRenderer.subscriptionButton` for
    /// `channelId`. Buttons for other channels (related videos' menus) are skipped.
    nonisolated func parseIsSubscribed(from json: [String: Any], channelId: String) -> Bool? {
        var found: Bool?
        func walk(_ obj: Any, depth: Int = 0) {
            guard found == nil, depth < 50 else { return }
            if let dict = obj as? [String: Any] {
                if let button = dict["subscribeButtonRenderer"] as? [String: Any],
                    button["channelId"] as? String == channelId,
                    let subscribed = button["subscribed"] as? Bool
                {
                    found = subscribed
                    return
                }
                if let owner = dict["videoOwnerRenderer"] as? [String: Any],
                    let browse = (owner["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any],
                    browse["browseId"] as? String == channelId,
                    let subscribed = (owner["subscriptionButton"] as? [String: Any])?["subscribed"] as? Bool
                {
                    found = subscribed
                    return
                }
                for value in dict.values { walk(value, depth: depth + 1) }
            } else if let array = obj as? [Any] {
                for item in array { walk(item, depth: depth + 1) }
            }
        }
        walk(json)
        return found
    }

    /// The account's state for the video's own channel: the channel comes from the
    /// `videoOwnerRenderer`, which only the watched video has (related tiles do not).
    nonisolated func parseOwnerIsSubscribed(from json: [String: Any]) -> Bool? {
        parseOwnerChannelId(from: json).flatMap { parseIsSubscribed(from: json, channelId: $0) }
    }

    /// The watched video's channel, from its `videoOwnerRenderer`.
    nonisolated func parseOwnerChannelId(from json: [String: Any]) -> String? {
        var ownerId: String?
        func walk(_ obj: Any, depth: Int = 0) {
            guard ownerId == nil, depth < 50 else { return }
            if let dict = obj as? [String: Any] {
                if let owner = dict["videoOwnerRenderer"] as? [String: Any],
                    let browse = (owner["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any]
                {
                    ownerId = browse["browseId"] as? String
                    return
                }
                for value in dict.values { walk(value, depth: depth + 1) }
            } else if let array = obj as? [Any] {
                for item in array { walk(item, depth: depth + 1) }
            }
        }
        walk(json)
        return ownerId
    }

    /// Adds a video to the authenticated user's Watch Later playlist (id "WL").
    /// Uses the TVHTML5 client's `browse_edit_playlist` endpoint with ACTION_ADD_VIDEO,
    /// mirroring the Android SmartTube `PlaylistPresenter` → `ACTION_ADD_VIDEO` flow.
    /// Requires authentication.
    ///
    /// Returns the new entry's `setVideoId` when the response carries one
    /// (`playlistEditResults[].playlistEditVideoAddedResultData.setVideoId`), so a video shown
    /// in the Watch Later list before YouTube's index catches up can still be removed (#157).
    @discardableResult
    public func addToWatchLater(videoId: String) async throws -> String? {
        var body = makeBody(client: tvClientContext)
        body["playlistId"] = "WL"
        body["actions"] = [["addedVideoId": videoId, "action": "ACTION_ADD_VIDEO"]]
        let response = try await postTV(endpoint: "browse/edit_playlist", body: body)
        let setVideoId = Self.findPlaylistEntryToken(in: response)
        tubeLog.notice(
            "addToWatchLater videoId=\(videoId, privacy: .public) setVideoId=\(setVideoId ?? "nil", privacy: .public)")
        return setVideoId
    }

    /// Removes a video from the authenticated user's Watch Later playlist (id \"WL\").
    ///
    /// Unlike `addToWatchLater` (which only needs the video ID), removal is keyed by
    /// `setVideoId` — the playlist-entry token from that video's `playlistVideoRenderer`
    /// (see `parsePlaylistVideoRenderer` in InnerTubeAPI+VideoRenderers.swift). A playlist
    /// can hold the same video more than once, so InnerTube's `ACTION_REMOVE_VIDEO` removes
    /// a specific *entry*, not "any entry with this video ID" — sending the raw video ID
    /// under a `removedVideoId` key (the previous behavior, #122) is not a field this action
    /// recognizes and the removal silently fails.
    /// Requires authentication.
    public func removeFromWatchLater(setVideoId: String) async throws {
        var body = makeBody(client: tvClientContext)
        body["playlistId"] = "WL"
        body["actions"] = [["setVideoId": setVideoId, "action": "ACTION_REMOVE_VIDEO"]]
        _ = try await postTV(endpoint: "browse/edit_playlist", body: body)
        tubeLog.notice("removeFromWatchLater setVideoId=\(setVideoId, privacy: .public)")
    }

    /// Adds a video to an arbitrary user playlist (#8). Same mechanics as `addToWatchLater`,
    /// generalized to any `playlistId` from `fetchUserPlaylists()`.
    /// Requires authentication.
    public func addToPlaylist(playlistId: String, videoId: String) async throws {
        var body = makeBody(client: tvClientContext)
        body["playlistId"] = playlistId
        body["actions"] = [["addedVideoId": videoId, "action": "ACTION_ADD_VIDEO"]]
        _ = try await postTV(endpoint: "browse/edit_playlist", body: body)
        tubeLog.notice("addToPlaylist playlistId=\(playlistId, privacy: .public) videoId=\(videoId, privacy: .public)")
    }

    /// Removes a video from an arbitrary user playlist (#8). Same mechanics as
    /// `removeFromWatchLater` — keyed by `setVideoId`, not the raw video ID (see that
    /// function's doc comment for why).
    /// Requires authentication.
    public func removeFromPlaylist(playlistId: String, setVideoId: String) async throws {
        var body = makeBody(client: tvClientContext)
        body["playlistId"] = playlistId
        body["actions"] = [["setVideoId": setVideoId, "action": "ACTION_REMOVE_VIDEO"]]
        _ = try await postTV(endpoint: "browse/edit_playlist", body: body)
        tubeLog.notice(
            "removeFromPlaylist playlistId=\(playlistId, privacy: .public) setVideoId=\(setVideoId, privacy: .public)"
        )
    }

    /// Sends a feed feedback signal to YouTube.
    /// Used for "Not interested", "Don't like this video", and "Don't recommend channel" —
    /// all three actions share this endpoint and differ only in their `feedbackToken`.
    /// Tokens are parsed from `videoRenderer.menu.menuRenderer.items` in the feed response.
    /// Requires authentication.
    public func sendFeedback(token: String) async throws {
        var body = makeBody(client: tvClientContext)
        body["feedbackTokens"] = [token]
        _ = try await postTV(endpoint: "feedback", body: body)
        tubeLog.notice("sendFeedback token=\(token.prefix(20), privacy: .public)…")
    }

    /// Sends a feed feedback signal when no pre-fetched token is available.
    ///
    /// The TV client home feed omits per-video feedback menu items, so
    /// `Video.notInterestedToken` / `dontLikeToken` / `hideChannelToken` are `nil`
    /// for authenticated home-feed results. This method fetches the token on-demand
    /// via a WEB client `/next` request for the given video, then calls `sendFeedback`.
    ///
    /// - Parameters:
    ///   - videoId: The YouTube video ID to act on.
    ///   - iconType: The InnerTube icon type string identifying the action:
    ///     `"NOT_INTERESTED"`, `"DISLIKE"`, or `"BLOCK_CHANNEL"`.
    ///
    /// If YouTube's response does not include a matching token, the method returns
    /// silently (it logs a warning but does not throw) so the caller's hide-from-feed
    /// notification can still be posted.
    public func sendFeedbackForVideo(videoId: String, iconType: String) async throws {
        var body = makeBody(client: webClientContext)
        body["videoId"] = videoId
        let nextData = try await post(endpoint: "next", body: body)
        guard let token = parseFeedbackToken(iconType: iconType, from: nextData) else {
            tubeLog.warning(
                "sendFeedbackForVideo: no \(iconType, privacy: .public) token in /next for videoId=\(videoId, privacy: .public)"
            )
            return
        }
        try await sendFeedback(token: token)
    }

    /// Walks a `/next` (WEB) response and returns the first `feedbackEndpoint` token
    /// whose `menuServiceItemRenderer.icon.iconType` matches `iconType`.
    private func parseFeedbackToken(iconType: String, from json: [String: Any]) -> String? {
        var found: String? = nil
        func walk(_ obj: Any, depth: Int = 0) {
            guard found == nil, depth < 50 else { return }
            if let dict = obj as? [String: Any] {
                if let svc = dict["menuServiceItemRenderer"] as? [String: Any],
                    let endpoint = svc["serviceEndpoint"] as? [String: Any],
                    let token = (endpoint["feedbackEndpoint"] as? [String: Any])?["feedbackToken"] as? String,
                    let type = (svc["icon"] as? [String: Any])?["iconType"] as? String,
                    type == iconType
                {
                    found = token
                    return
                }
                for value in dict.values { walk(value, depth: depth + 1) }
            } else if let arr = obj as? [Any] {
                for item in arr { walk(item, depth: depth + 1) }
            }
        }
        walk(json)
        return found
    }

    // MARK: - Next (related videos / SuggestionsController equivalent)

    /// Fetches related/suggested videos and the current like status for a video.
    /// When authenticated, uses TVHTML5 on youtubei.googleapis.com so the Bearer
    /// token is accepted and the response includes the user's current like state.
    /// Without auth, falls back to the WEB client (like status will be .none).
    /// Mirrors Android's SuggestionsController + LikeDislikePresenter.
    public func fetchNextInfo(videoId: String) async throws -> NextInfo {
        let isAuth = authToken != nil
        var tvBody = makeBody(client: isAuth ? tvClientContext : webClientContext)
        tvBody["videoId"] = videoId

        if isAuth {
            // TV client (/next) returns like status + related but omits
            // engagementPanels (where chapters live). Make a second sequential
            // WEB /next call to extract chapters — no auth needed.
            // (async let cannot be used here: [String:Any] is not Sendable in Swift 6.)
            var webBody = makeBody(client: webClientContext)
            webBody["videoId"] = videoId
            let tvData = try await postTV(endpoint: "next", body: tvBody)
            let webData = try await post(endpoint: "next", body: webBody)
            let videos = parseRelatedVideos(from: webData)  // WEB client has compactVideoRenderer; TV client does not
            let status = parseLikeStatus(from: tvData)
            let chapters = parseChapters(from: webData)
            tubeLog.notice(
                "fetchNextInfo (auth) → related=\(videos.count, privacy: .public) chapters=\(chapters.count, privacy: .public)"
            )
            return NextInfo(
                relatedVideos: videos, likeStatus: status, chapters: chapters,
                isSubscribed: parseOwnerIsSubscribed(from: tvData), channelId: parseOwnerChannelId(from: webData))
        } else {
            let data = try await post(endpoint: "next", body: tvBody)
            let videos = parseRelatedVideos(from: data)
            let chapters = parseChapters(from: data)
            tubeLog.notice(
                "fetchNextInfo (anon) → related=\(videos.count, privacy: .public) chapters=\(chapters.count, privacy: .public)"
            )
            return NextInfo(
                relatedVideos: videos, likeStatus: .none, chapters: chapters, channelId: parseOwnerChannelId(from: data)
            )
        }
    }

    // MARK: - Comments

    /// Fetches the first page of top-level comments for a video.
    /// Uses the WEB client: calls `/next` with the videoId to extract the
    /// comments continuation token from `engagementPanels`, then fetches comments.
    /// Returns an empty page when comments are disabled or the token is absent.
    public func fetchComments(videoId: String) async throws -> CommentsPage {
        var body = makeBody(client: webClientContext)
        body["videoId"] = videoId
        let nextData = try await post(endpoint: "next", body: body)
        guard let token = parseCommentsContinuationToken(from: nextData) else {
            tubeLog.notice("fetchComments: no comments token for videoId=\(videoId, privacy: .public)")
            return CommentsPage(comments: [], nextToken: nil)
        }
        let page = try await fetchComments(continuation: token)
        tubeLog.notice(
            "fetchComments videoId=\(videoId, privacy: .public) → \(page.comments.count, privacy: .public) comments")
        return page
    }

    /// Fetches the page a comments continuation points to: the next page of top-level
    /// comments (`CommentsPage.nextToken`) or a page of replies (`Comment.repliesToken`).
    public func fetchComments(continuation token: String) async throws -> CommentsPage {
        let body = makeBody(client: webClientContext, continuationToken: token)
        return parseComments(from: try await post(endpoint: "next", body: body))
    }

    // MARK: - Private social parsers

    /// Parses the user's current like/dislike state from a `/next` response.
    ///
    /// Handles two layouts:
    /// - WEB client: `videoPrimaryInfoRenderer.likeStatus` → string "LIKE" / "DISLIKE" / "INDIFFERENT"
    /// - TV/WEB client: `segmentedLikeDislikeButtonRenderer.{like,dislike}Button.toggleButtonRenderer.isToggled`
    private func parseLikeStatus(from json: [String: Any]) -> LikeStatus {
        var found: LikeStatus? = nil
        func walk(_ obj: Any, depth: Int = 0) {
            guard found == nil else { return }
            guard depth < 50 else { return }
            if let dict = obj as? [String: Any] {
                // Strategy 1: direct likeStatus string (videoPrimaryInfoRenderer on WEB)
                if let statusStr = dict["likeStatus"] as? String {
                    switch statusStr {
                    case "LIKE": found = .like
                    case "DISLIKE": found = .dislike
                    default: found = LikeStatus.none
                    }
                    return
                }
                // Strategy 2: segmentedLikeDislikeButtonRenderer (WEB + TV clients)
                if let seg = dict["segmentedLikeDislikeButtonRenderer"] as? [String: Any] {
                    let liked =
                        (seg["likeButton"] as? [String: Any])
                        .flatMap { $0["toggleButtonRenderer"] as? [String: Any] }
                        .flatMap { $0["isToggled"] as? Bool } ?? false
                    let disliked =
                        (seg["dislikeButton"] as? [String: Any])
                        .flatMap { $0["toggleButtonRenderer"] as? [String: Any] }
                        .flatMap { $0["isToggled"] as? Bool } ?? false
                    found = liked ? .like : disliked ? .dislike : LikeStatus.none
                    return
                }
                for value in dict.values { walk(value, depth: depth + 1) }
            } else if let arr = obj as? [Any] {
                for item in arr { walk(item, depth: depth + 1) }
            }
        }
        walk(json)
        tubeLog.notice("parseLikeStatus → \(String(describing: found ?? .none), privacy: .public)")
        return found ?? .none
    }

    /// Parses related / suggested videos from a `/next` response.
    /// Related videos appear as `compactVideoRenderer` in `secondaryResults`.
    private func parseRelatedVideos(from json: [String: Any]) -> [Video] {
        var videos: [Video] = []
        var rendererKeysFound: Set<String> = []
        func walk(_ obj: Any, depth: Int = 0) {
            guard depth < 50 else { return }
            if let dict = obj as? [String: Any] {
                // Collect any *Renderer keys for diagnostics
                for k in dict.keys where k.hasSuffix("Renderer") { rendererKeysFound.insert(k) }
                if let r = dict["compactVideoRenderer"] as? [String: Any],
                    let v = parseVideoRenderer(r)
                {
                    videos.append(v)
                } else if let lockup = dict["lockupViewModel"] as? [String: Any] {
                    // WEB secondaryResults since 2025; skip mixes and playlists.
                    if lockup["contentType"] as? String == "LOCKUP_CONTENT_TYPE_VIDEO",
                        let v = parseLockupViewModel(lockup)
                    {
                        videos.append(v)
                    }
                } else {
                    for value in dict.values { walk(value, depth: depth + 1) }
                }
            } else if let arr = obj as? [Any] {
                for item in arr { walk(item, depth: depth + 1) }
            }
        }
        walk(json)
        tubeLog.notice(
            "[parseRelatedVideos] found=\(videos.count, privacy: .public) rendererKeys=\(rendererKeysFound.sorted().joined(separator: ","), privacy: .public)"
        )
        return Array(videos.filter { !$0.isShort }.prefix(25))
    }

    /// Parses video chapters from a `/next` response.
    /// Chapters live in `engagementPanels[].engagementPanelSectionListRenderer
    ///   .content.macroMarkersListRenderer.contents[].macroMarkersListItemRenderer`.
    /// Each item carries a `title` text object and either
    ///   - `onTap.watchEndpoint.startTimeSeconds` (Int) — preferred, or
    ///   - `timeDescription` text object — fallback (parsed via `parseDuration`).
    private func parseChapters(from json: [String: Any]) -> [Chapter] {
        var chapters: [Chapter] = []
        func walk(_ obj: Any, depth: Int = 0) {
            guard depth < 50 else { return }
            if let dict = obj as? [String: Any] {
                if let renderer = dict["macroMarkersListItemRenderer"] as? [String: Any] {
                    let title = (renderer["title"] as? [String: Any]).flatMap { extractText($0) } ?? ""
                    // startTimeSeconds arrives as Int, Double, or NSNumber depending on
                    // how JSONSerialization bridges the JSON number — handle all three.
                    let startTime: TimeInterval? = {
                        if let watchEndpoint = (renderer["onTap"] as? [String: Any])
                            .flatMap({ $0["watchEndpoint"] as? [String: Any] })
                        {
                            let raw = watchEndpoint["startTimeSeconds"]
                            if let n = raw as? Int { return TimeInterval(n) }
                            if let n = raw as? Double { return n }
                            if let n = raw as? NSNumber { return n.doubleValue }
                            if let s = raw as? String { return TimeInterval(s) }
                        }
                        // Fallback: parse the visible time description (e.g. "1:23")
                        return (renderer["timeDescription"] as? [String: Any])
                            .flatMap { extractText($0) }
                            .flatMap { parseDuration($0) }
                    }()
                    if let t = startTime {
                        chapters.append(Chapter(title: title, startTime: t))
                    }
                    return
                }
                for value in dict.values { walk(value, depth: depth + 1) }
            } else if let arr = obj as? [Any] {
                for item in arr { walk(item, depth: depth + 1) }
            }
        }
        walk(json)
        // The same chapters can appear in more than one engagement panel.
        var seen = Set<TimeInterval>()
        return chapters.sorted { $0.startTime < $1.startTime }.filter { seen.insert($0.startTime).inserted }
    }

    /// Finds the comments continuation token inside the `engagementPanels` of a
    /// `/next` response — looks for the panel whose `panelIdentifier` or header title
    /// contains "comment".
    private func parseCommentsContinuationToken(from json: [String: Any]) -> String? {
        guard let panels = json["engagementPanels"] as? [[String: Any]] else { return nil }
        for panel in panels {
            guard let pslr = panel["engagementPanelSectionListRenderer"] as? [String: Any] else { continue }
            let panelId = pslr["panelIdentifier"] as? String ?? ""
            let headerTitle: String = {
                let header = pslr["header"] as? [String: Any]
                let thr = header?["engagementPanelTitleHeaderRenderer"] as? [String: Any]
                return (thr?["title"] as? [String: Any]).flatMap { extractText($0) } ?? ""
            }()
            guard panelId.lowercased().contains("comment") || headerTitle.lowercased().contains("comment") else {
                continue
            }
            var found: String? = nil
            func findToken(_ obj: Any, depth: Int = 0) {
                guard found == nil else { return }
                guard depth < 50 else { return }
                if let dict = obj as? [String: Any] {
                    if let contItem = dict["continuationItemRenderer"] as? [String: Any],
                        let endpoint = contItem["continuationEndpoint"] as? [String: Any],
                        let cmd = endpoint["continuationCommand"] as? [String: Any],
                        let t = cmd["token"] as? String
                    {
                        found = t
                        return
                    }
                    for v in dict.values { findToken(v, depth: depth + 1) }
                } else if let arr = obj as? [Any] {
                    for item in arr { findToken(item, depth: depth + 1) }
                }
            }
            findToken(pslr["content"] as Any)
            if let t = found { return t }
        }
        return nil
    }

    /// Parses a comments or replies continuation `/next` response.
    /// The item list (`onResponseReceivedEndpoints[]` reload/append `continuationItems`)
    /// gives the order, each thread's replies token and the next-page token. The text,
    /// author and counts live in `frameworkUpdates.entityBatchUpdate.mutations[]`
    /// as `commentEntityPayload`, matched by `commentId`.
    func parseComments(from json: [String: Any]) -> CommentsPage {
        // Thread items nest it twice (`commentViewModel.commentViewModel`), reply items once.
        func commentId(_ obj: Any?) -> String? {
            ((obj as? [String: Any])?["commentViewModel"] as? [String: Any])?["commentId"] as? String
        }
        // Infinite-scroll items carry `continuationEndpoint`; "Show more replies" a button.
        func token(_ obj: Any?) -> String? {
            guard let item = obj as? [String: Any] else { return nil }
            let command =
                (item["continuationEndpoint"] as? [String: Any])
                ?? (((item["button"] as? [String: Any])?["buttonRenderer"] as? [String: Any])?["command"]
                    as? [String: Any])
            return (command?["continuationCommand"] as? [String: Any])?["token"] as? String
        }

        var order: [String] = []
        var repliesTokens: [String: String] = [:]
        var nextToken: String?
        for endpoint in json["onResponseReceivedEndpoints"] as? [[String: Any]] ?? [] {
            let action =
                (endpoint["reloadContinuationItemsCommand"] ?? endpoint["appendContinuationItemsAction"])
                as? [String: Any]
            for item in action?["continuationItems"] as? [[String: Any]] ?? [] {
                if let thread = item["commentThreadRenderer"] as? [String: Any] {
                    guard let id = commentId(thread["commentViewModel"]) else { continue }
                    order.append(id)
                    let replies =
                        (thread["replies"] as? [String: Any])?["commentRepliesRenderer"] as? [String: Any]
                    let first = (replies?["contents"] as? [[String: Any]])?.first
                    repliesTokens[id] = token(first?["continuationItemRenderer"])
                } else if let id = commentId(item) {
                    order.append(id)
                } else if let next = token(item["continuationItemRenderer"]) {
                    nextToken = next
                }
            }
        }

        let mutations =
            ((json["frameworkUpdates"] as? [String: Any])?["entityBatchUpdate"] as? [String: Any])?["mutations"]
            as? [[String: Any]] ?? []
        let payloads = mutations.compactMap { $0["payload"] as? [String: Any] }
        // The like state is its own entity, keyed by the comment's `toolbarStateKey`.
        let likedKeys = Set(
            payloads.compactMap { payload -> String? in
                let state = payload["engagementToolbarStateEntityPayload"] as? [String: Any]
                return state?["likeState"] as? String == "TOOLBAR_LIKE_STATE_LIKED" ? state?["key"] as? String : nil
            })
        var byId: [String: Comment] = [:]
        for payload in payloads {
            guard let cep = payload["commentEntityPayload"] as? [String: Any],
                let properties = cep["properties"] as? [String: Any],
                let id = properties["commentId"] as? String
            else { continue }
            let author = cep["author"] as? [String: Any]
            let toolbar = cep["toolbar"] as? [String: Any]
            let isLiked = (properties["toolbarStateKey"] as? String).map(likedKeys.contains) ?? false
            byId[id] = Comment(
                id: id,
                author: author?["displayName"] as? String ?? "",
                authorAvatarURL: (author?["avatarThumbnailUrl"] as? String).flatMap { URL(string: $0) },
                text: (properties["content"] as? [String: Any])?["content"] as? String ?? "",
                likeCount: toolbar?[isLiked ? "likeCountLiked" : "likeCountNotliked"] as? String ?? "",
                publishedTime: properties["publishedTime"] as? String ?? "",
                isLiked: isLiked,
                replyCount: toolbar?["replyCount"] as? String ?? "",
                repliesToken: repliesTokens[id]
            )
        }
        let comments = order.compactMap { byId[$0] }
        tubeLog.notice(
            "parseComments → \(comments.count, privacy: .public) comments, next=\(nextToken != nil, privacy: .public)")
        return CommentsPage(comments: comments, nextToken: nextToken)
    }

    // MARK: - Private: parseVideoRenderer passthrough
    // Social parsers (parseRelatedVideos) call parseVideoRenderer which lives in
    // InnerTubeAPI+VideoRenderers.swift. Because both files declare extensions on the
    // same actor, Swift resolves the call correctly at compile time.
}
