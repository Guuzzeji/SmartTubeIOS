@preconcurrency import AVFoundation
import SmartTubeIOSCore
import UIKit
import os

private typealias VideoFormat = SmartTubeIOSCore.VideoFormat

private let playerLog = AppLogger(category: "Player")

/// Client-specific HLS settings used for both initial playback and quality changes.
struct HLSPlaybackPolicy: Equatable, Sendable {
    let userAgent: String
    let maximumHeight: Int?
    let filtersMasterManifest: Bool
    let requiresH264: Bool

    static func resolve(label: String, isHLS: Bool) -> Self {
        guard isHLS else {
            return Self(
                userAgent: "com.google.ios.youtube/19.45.4 (iPhone16,2; U; CPU iOS 18_1_0 like Mac OS X)",
                maximumHeight: nil,
                filtersMasterManifest: false,
                requiresH264: false
            )
        }
        if label.localizedCaseInsensitiveContains("visionos") {
            return Self(
                userAgent: InnerTubeClients.VisionOS.userAgent,
                maximumHeight: InnerTubeClients.VisionOS.maximumHLSHeight,
                filtersMasterManifest: true,
                requiresH264: true
            )
        }
        if label.contains("WebSafari") {
            return Self(
                userAgent: InnerTubeClients.WebSafari.userAgent,
                maximumHeight: nil,
                filtersMasterManifest: false,
                requiresH264: false
            )
        }
        return Self(
            userAgent: "com.google.ios.youtube/19.45.4 (iPhone16,2; U; CPU iOS 18_1_0 like Mac OS X)",
            maximumHeight: nil,
            filtersMasterManifest: false,
            requiresH264: false
        )
    }

    func cappedHeight(requested: Int?) -> Int? {
        guard let maximumHeight else { return requested }
        return min(requested ?? maximumHeight, maximumHeight)
    }

    func allowsFormat(height: Int, mimeType: String) -> Bool {
        if let maximumHeight, height > maximumHeight { return false }
        if requiresH264, !mimeType.contains("avc1") { return false }
        return true
    }
}

// MARK: - Exhaustive Playback Retry

extension PlaybackViewModel {

    // MARK: - Entry Points

    /// Main retry entry point. Called whenever the primary iOS stream fails.
    ///
    /// Strategy:
    ///   Phase 0 — Authenticated TV client: when logged in, the TV client with
    ///             `html5Preference: HTML5_PREF_WANTS` returns `streamingData` including
    ///             an `hlsManifestUrl`. Authenticated HLS URLs bypass rqh=1 CDN enforcement
    ///             and enable quality switching via AVPlayer ABR. Skipped if not logged in.
    ///   Phase 1 — TV embedded (TVHTML5_SIMPLY_EMBEDDED_PLAYER): returns HLS for most
    ///             embeddable videos without pot/rqh=1 restriction.
    ///   Phase 2 — try HLS + adaptive from iOS and Android clients in order.
    ///   Phase 3 — Android VR (Oculus Quest client, nameID=28): per yt-dlp research, this
    ///             client is exempt from the PO-token / rqh=1 requirement on adaptive streams.
    ///             Correct VR headers (nameID=28, Oculus UA on googleapis.com) are required.
    ///   Phase 4 — if all adaptive attempts fail, fall back to the Android muxed 360p stream.
    ///   The entire cycle repeats up to 3 times to survive transient network errors.
    func exhaustiveRetry(
        video: Video, originalError: Error?, playerInfo: PlayerInfo? = nil, cached: CachedVideoData? = nil
    ) async {
        // Testing override: --uitesting-force-stream-method restricts the retry to a
        // single named client so UI tests can probe one path at a time.
        if let method = StreamMethodProbeSupport.forcedStreamMethod {
            await probeStreamMethod(method, video: video)
            return
        }
        if await playCachedWebViewHLS(video: video, playerInfo: playerInfo, cached: cached) { return }
        if await runStreamRace(video: video, playerInfo: playerInfo, cached: cached) { return }
        if await playSerialWebViewHLS(video: video, playerInfo: playerInfo, cached: cached) { return }
        for attempt in 1...3 {
            guard !Task.isCancelled else { return }
            retryAttempts = attempt
            isLoading = true
            retryStatusMessage = attempt == 1 ? "Trying alternative sources\u{2026}" : "Retrying (\(attempt)/3)\u{2026}"
            playerLog.notice("Exhaustive retry \(attempt)/3 for \(video.id)")

            // Evict the stale cache entry so each attempt gets fresh signed URLs.
            await VideoPreloadCache.shared.invalidatePlayerInfo(for: video.id)

            // --- Parallel fetch: fire all 7 API calls concurrently ---
            //
            // Each fetchPlayerInfo* is an independent network round-trip (~0.5–1 s).
            // Running them serially added 3.5–7 s of unnecessary latency on every load
            // for videos where the first few clients fail (rqh=1, embedding-disabled, etc.).
            // Running them in parallel collapses that to ~1 s (slowest single fetch).
            //
            // Play strategy:
            //  • HLS results are tried immediately as they arrive — first HLS success wins.
            //  • Non-HLS (adaptive-only) results are queued and tried in priority order
            //    after all fetches complete, so the fastest HLS client always gets priority
            //    regardless of which fetch finished first.
            //
            // Priority (lower = higher priority, mirrors proven probe data 2026-06-05):
            //   0 TVAuth  1 MWEB  2 TVEmbedded  3 WebSafari  4 iOS  5 Android  6 AndroidVR

            // Capture @MainActor state before entering the task group.
            let capturedEarlyTask = tvEmbeddedEarlyTask
            tvEmbeddedEarlyTask = nil
            let capturedHasAuth = hasAuthToken

            // Task group result carrier — @unchecked Sendable because PlayerInfo is accessed
            // only from @MainActor (the `for await` body runs on the calling actor).
            struct _FR: @unchecked Sendable {
                let priority: Int
                let label: String
                let info: PlayerInfo
                let skipMuxed: Bool
            }
            enum _FO: @unchecked Sendable {
                case result(_FR)
                case ipBlocked(Error)
            }

            var pendingNonHLS: [_FR] = []  // adaptive-only results, tried after all fetches
            var androidInfoForMuxed: PlayerInfo?
            var fetchIPBlockError: Error?
            var parallelPlaySucceeded = false

            await withTaskGroup(of: Optional<_FO>.self) { fetchGroup in

                // 0 — TVAuth (authenticated TV client, HLS)
                if capturedHasAuth {
                    fetchGroup.addTask {
                        guard
                            let info = await self.fetchLogged(
                                "fetchPlayerInfoAuthenticated",
                                { try await self.api.fetchPlayerInfoAuthenticated(videoId: video.id) })
                        else { return nil }
                        return .result(_FR(priority: 0, label: "TVAuth[\(attempt)]", info: info, skipMuxed: true))
                    }
                }

                // 1 — MWEB (no embedding restriction, no pot= required for HLS)
                fetchGroup.addTask {
                    guard
                        let info = await self.fetchLogged(
                            "fetchPlayerInfoMWEB", { try await self.api.fetchPlayerInfoMWEB(videoId: video.id) })
                    else { return nil }
                    return .result(_FR(priority: 1, label: "MWEB[\(attempt)]", info: info, skipMuxed: true))
                }

                // 2 — TVEmbedded (consume fix2/fix30 pre-fetch if available)
                let earlyTask2 = capturedEarlyTask
                fetchGroup.addTask {
                    if let et = earlyTask2, let info = await et.value {
                        return .result(_FR(priority: 2, label: "TVEmbedded[\(attempt)]", info: info, skipMuxed: true))
                    }
                    guard
                        let info = await self.fetchLogged(
                            "fetchPlayerInfoTVEmbedded",
                            { try await self.api.fetchPlayerInfoTVEmbedded(videoId: video.id) })
                    else { return nil }
                    return .result(_FR(priority: 2, label: "TVEmbedded[\(attempt)]", info: info, skipMuxed: true))
                }

                // 3 — WebSafari (WEB + macOS Safari UA, HLS for embedding-disabled)
                fetchGroup.addTask {
                    guard
                        let info = await self.fetchLogged(
                            "fetchPlayerInfoWebSafari",
                            { try await self.api.fetchPlayerInfoWebSafari(videoId: video.id) })
                    else { return nil }
                    return .result(_FR(priority: 3, label: "WebSafari[\(attempt)]", info: info, skipMuxed: true))
                }

                // 4 — iOS (authenticated preferred; IP-block detection)
                let hasAuth4 = capturedHasAuth
                fetchGroup.addTask {
                    do {
                        let info: PlayerInfo
                        if hasAuth4,
                            let auth = await self.fetchLogged(
                                "fetchPlayerInfoiOSAuthenticated",
                                { try await self.api.fetchPlayerInfoiOSAuthenticated(videoId: video.id) })
                        {
                            info = auth
                        } else {
                            info = try await self.api.fetchPlayerInfo(videoId: video.id)
                        }
                        return .result(_FR(priority: 4, label: "iOS[\(attempt)]", info: info, skipMuxed: true))
                    } catch {
                        if case APIError.ipBlocked = error { return .ipBlocked(error) }
                        return nil
                    }
                }

                // 5 — Android (IP-block detection; saved for muxed fallback)
                fetchGroup.addTask {
                    do {
                        let info = try await self.api.fetchPlayerInfoAndroid(videoId: video.id)
                        return .result(_FR(priority: 5, label: "Android[\(attempt)]", info: info, skipMuxed: true))
                    } catch {
                        if case APIError.ipBlocked = error { return .ipBlocked(error) }
                        return nil
                    }
                }

                // 6 — AndroidVR (CDN-exempt rqh=1, 2s composition timeout)
                fetchGroup.addTask {
                    guard
                        let info = await self.fetchLogged(
                            "fetchPlayerInfoAndroidVR",
                            { try await self.api.fetchPlayerInfoAndroidVR(videoId: video.id) })
                    else { return nil }
                    return .result(_FR(priority: 6, label: "AndroidVR[\(attempt)]", info: info, skipMuxed: true))
                }

                // Process results as they arrive
                for await maybeOutcome in fetchGroup {
                    guard let outcome = maybeOutcome else { continue }
                    switch outcome {
                    case .ipBlocked(let err):
                        fetchIPBlockError = err
                        fetchGroup.cancelAll()
                        return
                    case .result(let r):
                        // Side-effects that need the concrete label/info
                        if r.label.hasPrefix("iOS[") {
                            await VideoPreloadCache.shared.store(playerInfo: r.info, for: video.id)
                        }
                        if r.label.hasPrefix("Android[") && !r.label.contains("VR") {
                            androidInfoForMuxed = r.info
                        }
                        // HLS present → try immediately; first success wins and cancels rest
                        if r.info.hlsURL != nil {
                            if await tryAllStreams(
                                video: video, info: r.info,
                                label: r.label, skipMuxed: r.skipMuxed)
                            {
                                parallelPlaySucceeded = true
                                fetchGroup.cancelAll()
                                return
                            }
                        } else {
                            // No HLS (adaptive/muxed only) → defer until all fetches done
                            pendingNonHLS.append(r)
                        }
                    }
                }
            }  // end withTaskGroup

            if parallelPlaySucceeded { return }

            if let ipErr = fetchIPBlockError {
                playerLog.error("❌ IP blocked during parallel fetch (attempt \(attempt)) — \(ipErr)")
                self.error = ipErr
                return
            }
            guard !Task.isCancelled else { return }

            // Try non-HLS results (adaptive-only) in priority order.
            //
            // AndroidVR (priority=6) is skipped when a muxed fallback is available:
            // its 2s loadTracks timeout would delay muxed play with no gain when all
            // other methods already failed. Instead, muxed plays immediately and
            // backgroundQualityUpgrade retries AndroidVR (+ TVEmbedded/MWEB) in the
            // background — upgrading to higher quality while the video is already playing.
            pendingNonHLS.sort { $0.priority < $1.priority }
            let hasMuxedFallback = androidInfoForMuxed?.bestMuxedDownloadURL != nil
            playerLog.notice(
                "[parallel fetch] attempt \(attempt): \(pendingNonHLS.count) non-HLS candidate(s) — trying in priority order (hasMuxed=\(hasMuxedFallback))"
            )
            for candidate in pendingNonHLS {
                guard !Task.isCancelled else { return }
                // Skip AndroidVR when muxed is available — see comment above.
                if hasMuxedFallback && candidate.label.hasPrefix("AndroidVR[") {
                    playerLog.notice(
                        "[parallel fetch] skipping \(candidate.label) (muxed available — background upgrade will retry)"
                    )
                    continue
                }
                if await tryAllStreams(
                    video: video, info: candidate.info,
                    label: candidate.label, skipMuxed: candidate.skipMuxed)
                {
                    return
                }
            }

            guard !Task.isCancelled else { return }

            // --- Muxed direct MP4 (360p last resort) ---
            // Only reached when ALL HLS + adaptive attempts above failed.
            // On success: schedule backgroundQualityUpgrade to try TVEmbedded/MWEB HLS
            // and AndroidVR adaptive in the background while the video is already playing.
            if let androidInfo = androidInfoForMuxed, androidInfo.bestMuxedDownloadURL != nil {
                isLoading = true
                retryStatusMessage = "Using fallback stream\u{2026}"
                playerLog.notice("[Android[\(attempt)]] All adaptive failed — trying muxed fallback")
                if await tryAllStreams(
                    video: video, info: androidInfo,
                    label: "Android[\(attempt)]/muxed")
                {
                    // Muxed playing — attempt quality upgrade in background while user watches.
                    let upgradeVideo = video
                    Task { [weak self] in await self?.backgroundQualityUpgrade(video: upgradeVideo) }
                    return
                }
                // Android muxed failed (possibly AVF -11828 "Cannot Open" on SABR/long-video URLs,
                // or URL expiry). Try the Web/iOS client muxed URL as a final rescue path.
                // fetchPlayerInfo() returns iOS-client playerInfo whose muxed URL is
                // CDN-signed with standard MP4 headers, avoiding the TVHTML5 SABR issue.
                playerLog.notice("[Android[\(attempt)]] Muxed failed — trying Web client muxed fallback")
                do {
                    let webInfo = try await api.fetchPlayerInfo(videoId: video.id)
                    if webInfo.bestMuxedDownloadURL != nil {
                        if await tryAllStreams(
                            video: video, info: webInfo,
                            label: "Web[\(attempt)]/muxed")
                        {
                            return
                        }
                    }
                } catch {
                    playerLog.error("Web client muxed fallback fetch failed (attempt \(attempt)): \(error)")
                }
            }
        }

        guard !Task.isCancelled else { return }
        playerLog.error("❌ All 3 retry attempts exhausted for \(video.id)")
        error = APIError.unavailable("Unable to play this video")
        isLoading = false
        onStreamsExhausted?(video)
    }

    /// Runs a client's fetch and logs why it failed, so a dead client shows up in the log.
    nonisolated func fetchLogged(
        _ name: String, _ fetch: @Sendable () async throws -> PlayerInfo
    ) async -> PlayerInfo? {
        do {
            return try await fetch()
        } catch {
            if !Task.isCancelled { playerLog.notice("[fallback] \(name) failed: \(error)") }
            return nil
        }
    }

    /// Kept for the `PlaybackQualityManagerDelegate` protocol.
    /// Quality-switch 403 errors start a fresh 3-attempt exhaustive cycle.
    func retryWith403Recovery(video: Video, originalError: Error?) async {
        playerLog.notice("403 recovery (quality switch) — exhaustive retry for \(video.id)")
        // Capture the current playback position so the new stream resumes from here.
        // Without this, attemptComposition / attemptURL have no seekTo target and the
        // new item starts from t=0 — causing the position-preservation assertion to fail.
        let pos = currentTime
        if pos > 0 {
            savedPositionToRestore = pos
        }
        retryAttempts = 0
        await exhaustiveRetry(video: video, originalError: originalError)
    }

    // MARK: - Stream Exhaustion

    /// Tries HLS → adaptive composition → (optionally) muxed direct from one PlayerInfo.
    /// Returns true if any stream starts playing successfully.
    /// - Parameter skipMuxed: When `true`, the muxed direct-MP4 fallback is skipped so that
    ///   the caller can try higher-priority clients before accepting the 360p muxed last-resort.
    func tryAllStreams(
        video: Video, info: PlayerInfo, label: String,
        skipMuxed: Bool = false
    ) async -> Bool {
        let hasHLS = info.hlsURL != nil
        let hasDASH = info.dashURL != nil
        let hasAdaptiveVideo = qualityCapVideoURL(from: info.formats) != nil
        let hasAdaptiveAudio = info.bestAdaptiveAudioURL != nil
        let hasMuxed = info.bestMuxedDownloadURL != nil
        // Diagnostic: show first adaptive video URL prefix to detect SABR (c=TVHTML5) vs standard
        let firstAdaptiveURL =
            info.formats.first(where: {
                $0.mimeType.hasPrefix("video/mp4") && !$0.mimeType.contains(", ") && $0.url != nil
            })?.url?.absoluteString.prefix(200) ?? "none"
        playerLog.notice(
            "[\(label)] streams: HLS=\(hasHLS) DASH=\(hasDASH) adaptiveVideo=\(hasAdaptiveVideo) adaptiveAudio=\(hasAdaptiveAudio) muxed=\(hasMuxed) skipMuxed=\(skipMuxed) firstAdaptiveURL=\(firstAdaptiveURL)"
        )

        // 1. HLS manifest — best quality, native AVPlayer ABR, alternate audio renditions
        if let hlsURL = info.hlsURL {
            playerLog.notice("[\(label)] Trying HLS")
            if await attemptURL(hlsURL, for: video, info: info, label: "\(label)/HLS") { return true }
            playerLog.notice("[\(label)] HLS failed — trying adaptive composition")
        }

        // 2. Adaptive composition — video-only + audio-only; avoids muxed CDN pot restrictions
        if let videoURL = qualityCapVideoURL(from: info.formats),
            let audioURL = info.bestAdaptiveAudioURL
        {
            // Guard: if every adaptive video URL is SABR (c=TVHTML5), AVURLAsset.loadTracks
            // will stall for 60 s then return -11828 "Cannot Open". Skip composition entirely
            // and let exhaustiveRetry's WKWebView path handle the video instead.
            if info.containsSabrFormats {
                playerLog.notice(
                    "[\(label)] All adaptive video URLs are SABR (c=TVHTML5) — skipping loadTracks stall, falling through"
                )
                // Guard: if every adaptive video URL has rqh=1, AVURLAsset.loadTracks stalls
                // for ~8 s on the CDN's byte-range probe because rqh=1 requires CDN auth that
                // URLSession cannot provide (same class of stall as SABR but shorter timeout).
                // Skip composition and route to WKWebView HLS (spc=-authenticated).
                // Exception: if a WKWebView-extracted pot= token is available (Option B), the
                // adaptive URLs have already had &pot=<token> appended via applyingPoToken(),
                // so CDN auth may succeed — attempt composition before falling through.
            } else if info.containsRqhAdaptiveFormats {
                let hasPot = await api.hasPoToken(for: video.id)
                // ANDROID_VR is exempt from CDN rqh=1 enforcement (no GVS_PO_TOKEN_POLICY
                // defined for android_vr per yt-dlp source). attemptComposition also has
                // this exemption via isAndroidVR, but it was unreachable from here because
                // this guard returned early before calling it. Allow VR through directly.
                let isAndroidVRLabel = label.contains("AndroidVR") || label.contains("ANDROID_VR")
                if hasPot || isAndroidVRLabel {
                    playerLog.notice(
                        "[\(label)] rqh=1 but \(hasPot ? "pot= token available" : "ANDROID_VR exempt") — attempting adaptive composition"
                    )
                    if await attemptComposition(
                        videoURL: videoURL, audioURL: audioURL,
                        for: video, info: info, label: label)
                    {
                        return true
                    }
                    playerLog.notice("[\(label)] adaptive composition with pot= failed — falling through")
                } else {
                    playerLog.notice(
                        "[\(label)] All adaptive video URLs are rqh=1 — skipping 8 s loadTracks stall, falling through")
                }
            } else {
                playerLog.notice("[\(label)] Trying adaptive composition")
                if await attemptComposition(
                    videoURL: videoURL, audioURL: audioURL,
                    for: video, info: info, label: label)
                {
                    return true
                }
                // A background prefetch may have stored an HLS URL in the cache while adaptive
                // was running (confirmed in logs: hls=true stored mid-retry for LSMQ3U1Thzw).
                // Check before falling through to muxed — HLS gives us multi-audio track support.
                let freshCachedInfo = await VideoPreloadCache.shared.consume(videoId: video.id).playerInfo
                if let freshCachedInfo, let freshHLSURL = freshCachedInfo.hlsURL, freshHLSURL != info.hlsURL {
                    playerLog.notice("[\(label)] HLS URL appeared in cache after adaptive failed — trying HLS")
                    if await attemptURL(
                        freshHLSURL, for: video, info: freshCachedInfo,
                        label: "\(label)/HLS-late")
                    {
                        return true
                    }
                }
                playerLog.notice("[\(label)] Adaptive composition failed — trying muxed")
            }
        }

        // 3. Muxed direct MP4 (itag=18, 360p — last resort, skipped when skipMuxed=true)
        if !skipMuxed, let muxedURL = info.bestMuxedDownloadURL {
            // Guard: TVHTML5 SABR-protocol URLs serve binary data, not a standard MP4 container.
            // AVPlayer returns -11828 (AVFoundationErrorDomain "Cannot Open") for these.
            if muxedURL.absoluteString.contains("c=TVHTML5") {
                playerLog.notice("[\(label)] Skipping SABR muxed URL (c=TVHTML5) — not a playable MP4")
            } else {
                playerLog.notice("[\(label)] Trying muxed")
                let muxedItag =
                    muxedURL.absoluteString
                    .components(separatedBy: "&")
                    .first(where: { $0.contains("itag=") })
                    .flatMap { $0.components(separatedBy: "=").last } ?? "?"
                let muxedBitrate =
                    info.formats.first(where: { $0.url == muxedURL })?.bitrate.map { "\($0/1000)kbps" } ?? "?"
                playerLog.notice(
                    "[\(label)] muxed candidate: itag=\(muxedItag) bitrate=\(muxedBitrate) url=\(muxedURL.absoluteString.prefix(100))"
                )
                if await attemptURL(muxedURL, for: video, info: info, label: "\(label)/muxed") { return true }
                playerLog.notice("[\(label)] Muxed failed — no more alternatives for this client")
            }
        }

        return false
    }

    func launchPhase2(video: Video, info: PlayerInfo, cached: CachedVideoData? = nil) {
        phase2Task?.cancel()
        phase2Task = Task(priority: .utility) { [weak self] in
            // Use the caller-supplied cached data when available so Phase 2 can use
            // already-consumed nextInfo/endCards/sponsorSegments instead of re-fetching.
            // Otherwise (pipeline sources, retry loops) read what VideoPreloadCache prefetched.
            // Sponsor segments are left out of that read: only the legacy Phase 1 applies
            // cached segments, so Phase 2 must still fetch them.
            let p2Cached: CachedVideoData
            if let cached {
                p2Cached = cached
            } else {
                let prefetched = await VideoPreloadCache.shared.consume(videoId: video.id)
                p2Cached = CachedVideoData(
                    playerInfo: prefetched.playerInfo, trackingURLs: prefetched.trackingURLs,
                    nextInfo: prefetched.nextInfo, endCards: prefetched.endCards, sponsorSegments: nil,
                    deArrowBranding: prefetched.deArrowBranding,
                    staleFields: prefetched.staleFields.subtracting([.sponsorSegments])
                )
            }
            await self?.loadAsyncPhase2(
                video: video, cached: p2Cached, info: info,
                cachedTrackingURLs: p2Cached.trackingURLs.flatMap { $0 }, authTrackingTask: nil,
                sponsorCached: cached?.sponsorSegments != nil
            )
        }
        // Background pre-warming runs alongside phase2:
        //  • muxed fallback → fetch AndroidVR playerInfo so quality-tap skips 403 recovery
        //  • adaptive playing → pre-warm tracks for the user's preferred quality tier
        prefetchTask?.cancel()
        if info.bestAdaptiveAudioURL == nil {
            prefetchTask = Task(priority: .utility) { [weak self] in
                await self?.fetchAndCacheAdaptivePlayerInfo(video: video)
            }
        } else if settings.preferredQuality != .auto {
            prefetchTask = Task(priority: .utility) { [weak self] in
                await self?.prefetchPreferredQualityTracks(info: info)
            }
        }
    }

    // MARK: - Helpers

    /// Returns the best adaptive video-only MP4 URL, respecting the user's quality preference.
    /// When `preferredQuality != .auto`, filters to formats at or below `maxHeight`, sorts
    /// by height descending then bitrate descending. Falls back to highest bitrate when no
    /// format meets the height cap.
    /// When `preferredQuality == .auto`, caps at the display's native resolution so the
    /// player never fetches a resolution higher than the screen can render.
    ///
    /// H.264 (avc1) is preferred over AV1 (av01) at any given resolution because Android-client
    /// AV1 streams require a proof-of-origin token (pot) that the app does not supply, causing
    /// systematic HTTP 403 errors on adaptive composition. H.264 streams are served without
    /// that restriction and are well-supported by AVFoundation.
    func qualityCapVideoURL(from formats: [SmartTubeIOSCore.VideoFormat]) -> URL? {
        let maxH: Int
        if let h = effectiveQuality.maxHeight {
            maxH = h
        } else {
            // Auto: cap at the display's native resolution — no benefit loading higher
            // than what the screen can actually render.
            maxH = Self.displayMaxVideoHeight()
        }
        return PlaybackQualityManager.selectBestVideoFormat(
            from: formats,
            preferredMaxHeight: maxH,
            preferH264: true
        )?.url
    }

    /// Returns the maximum video height (pixels) that this display can render for
    /// landscape 16:9 content. Used to cap quality in Auto mode.
    ///
    /// The shorter native-pixel dimension equals the landscape height — the maximum
    /// video height the screen can actually show for standard 16:9 YouTube content.
    static func displayMaxVideoHeight() -> Int {
        let bounds = UIScreen.main.nativeBounds
        return Int(max(bounds.width, bounds.height))
    }

}
