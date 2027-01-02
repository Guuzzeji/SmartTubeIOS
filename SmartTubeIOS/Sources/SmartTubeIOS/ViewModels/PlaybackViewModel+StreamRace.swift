@preconcurrency import AVFoundation
import SmartTubeIOSCore
import UIKit
import os

private let playerLog = AppLogger(category: "Player")

// The race between the paths `exhaustiveRetry` tries before its client chain.
extension PlaybackViewModel {

    // MARK: - Steps of exhaustiveRetry before the client chain

    /// Plays the WKWebView HLS URL cached for this video, if it still works.
    func playCachedWebViewHLS(video: Video, playerInfo: PlayerInfo?, cached: CachedVideoData?) async -> Bool {
        // Phase -1a: Cached WKWebView HLS URL shortcut — skip 5–9 s extraction when the
        // master manifest URL for this video was stored by a prior session or neighbour
        // pre-extraction. Falls through to live WKWebView extraction if the URL has expired
        // or if tryWebViewHLS fails (e.g. 403 on an expired signed URL).
        if let cachedHLSURL = await VideoPreloadCache.shared.cachedWKHLSURL(for: video.id) {
            playerLog.notice("[wkHLS] cached HLS URL found — probing validity")
            let nSolver = YouTubeWebViewHLSExtractor.shared.extractedNSolver
            // NOTE: Do NOT pass the BotGuard token (~107 chars) as poToken here.
            // The BotGuard pot= is for youtubei/v1/player API auth; it is NOT a valid CDN
            // segment token. Injecting it into segment URLs TRIGGERS pot= validation on CDN
            // servers that would otherwise not enforce rqh=1 (returning HTTP 206). The result
            // is that CDN rejects segments with the wrong pot= type (-12753/-12860) even though
            // it would have accepted them with pot=nil. Only WKWebView-player-minted tokens
            // (from serviceIntegrityDimensions.poToken) are valid CDN segment tokens.
            // fix25: Skip the HEAD probe if the URL was stored within the last 10 s.
            // A fresh URL's CDN
            // session is guaranteed active — probing wastes ~0.22s that the user perceives.
            // For older URLs (> 10s), keep the probe to detect expired manifest URLs early.
            let urlIsFresh = await VideoPreloadCache.shared.isWKHLSURLFresh(for: video.id, within: 10)
            if urlIsFresh {
                playerLog.notice("[wkHLS/fix25] fresh URL (< 10s) — skipping probe")
            }
            let probeValid: Bool
            if urlIsFresh {
                probeValid = true
            } else {
                probeValid = await isWKHLSURLValid(cachedHLSURL)
            }
            if probeValid {
                if await tryWebViewHLS(
                    cachedHLSURL, nSolver: nSolver, skipIfPfa1: true, for: video)
                {
                    playerLog.notice("[wkHLS] cached URL played — exhaustiveRetry done")
                    if let playerInfo { launchPhase2(video: video, info: playerInfo, cached: cached) }
                    return true
                }
                playerLog.notice(
                    "[wkHLS] cached URL failed (tryWebViewHLS) — invalidating and falling back to live WKWebView")
                await VideoPreloadCache.shared.invalidateWKHLSURL(for: video.id)
            } else {
                playerLog.notice(
                    "[wkHLS] cached URL expired (probe 403/timeout) — invalidating and using live extraction")
                await VideoPreloadCache.shared.invalidateWKHLSURL(for: video.id)
            }
        }
        return false
    }

    /// Races the three paths that work without waiting for each other. Returns true if one plays.
    func runStreamRace(video: Video, playerInfo: PlayerInfo?, cached: CachedVideoData?) async -> Bool {
        // Phase -2 + Phase -1b: race BotGuardWV adaptive path vs WKWebView HLS path.
        //
        // Both paths start simultaneously. They interleave cooperatively at every `await`
        // (suspension point) since both run on @MainActor. Whichever path reaches
        // `readyToPlay` first wins; the other task is cancelled immediately.
        //
        // Path A — BotGuardWV adaptive: waits for BotGuard mint (up to 6 s on cold start,
        //   <5 ms if already warm), probes CDN, tries WEB adaptive / proxy HLS / iOS+Android
        //   adaptive. Fast for videos where the CDN accepts the minted token (~1–2 s).
        //
        // Path B — WKWebView HLS: awaits `wkHLSEarlyTask` (started in loadAsync, already
        //   in-flight). Bypasses the 6 s BotGuard wait on cold starts. Fast for rqh=1 videos
        //   where the CDN probe returns 403 (~3–4 s from loadAsync start).
        //
        // Path C — AndroidVR adaptive: fetches playerInfo via the ANDROID_VR (Oculus Quest)
        //   client, which is CDN-exempt from rqh=1 / pot= token requirements. Runs concurrently
        //   with Path A and B. Expected ~2–3 s cold; beats serial WKWebView extraction (~3–5 s).
        //
        // fix30 (task #230): Pre-fetch TVEmbedded playerInfo in parallel with the race on iOS.
        // If all race paths fail, Phase 1 (TVEmbedded serial) can consume the already-resolved
        // result instead of waiting an additional ~0.5–1 s for a fresh network request.
        // tvOS already starts tvEmbeddedEarlyTask inside tryAllStreams (fix2); on iOS we fire
        // it here so the prefetch begins as soon as the race paths do.
        if tvEmbeddedEarlyTask == nil {
            let prefetchVideoId = video.id
            tvEmbeddedEarlyTask = Task { [weak self] in
                guard let self else { return nil }
                return await self.fetchLogged("fetchPlayerInfoTVEmbedded") {
                    try await self.api.fetchPlayerInfoTVEmbedded(videoId: prefetchVideoId)
                }
            }
            playerLog.notice("[TVEmbedded] fix30: started iOS TVEmbedded early pre-fetch alongside race paths")
        }
        //
        // Key safety property: the paths share one player, so each one claims the `PlayerSlot`
        // before it touches the player or the state that describes the playing stream. The
        // winner closes the slot, so a loser cannot replace it before it is cancelled.
        var raceWon = false
        var raceWinningPath = 0  // 0=A (BotGuardWV), 1=B (WKWebView HLS), 2=C (AndroidVR)
        let slot = PlayerSlot()
        await PlayerRace.$slot.withValue(slot) {
            await withTaskGroup(of: (Bool, Int).self) { raceGroup in
                // Path A, B, C are @MainActor methods — calling them via `await self.`
                // from these nonisolated closures hops to the main actor for each path.
                // They interleave cooperatively at every `await` suspension point.
                raceGroup.addTask { (await self.racePathA(video: video), 0) }
                raceGroup.addTask { (await self.racePathB(video: video), 1) }
                raceGroup.addTask { (await self.racePathC(video: video), 2) }
                for await (result, path) in raceGroup where result {
                    raceWon = true
                    raceWinningPath = path
                    raceGroup.cancelAll()
                    return
                }
            }
        }
        if raceWon {
            switch raceWinningPath {
            case 1:
                playerLog.notice(
                    "✅ [webView] Path B won — WKWebView HLS playing via wkHLSEarlyTask — exhaustiveRetry done")
                // tryWebViewHLS does not call launchPhase2 internally — do it here so Phase 2
                // metadata (nextVideo, endCards, sponsorSegments) is fetched and cached data is used.
                if let playerInfo { launchPhase2(video: video, info: playerInfo, cached: cached) }
            case 2:
                playerLog.notice("[AndroidVR] ✅ Path C won — AndroidVR adaptive — exhaustiveRetry done")
                // attemptComposition already called launchPhase2(vrInfo) with the correct AndroidVR
                // playerInfo. Do NOT call it again — a second call would cancel the first phase2Task
                // and restart it with the stale iOS playerInfo, reverting availableFormats to
                // rqh=1-blocked streams and breaking quality switches.
                //
                // If AndroidVR composed at low quality (maxH < 480 and below user's preferred),
                // schedule a background HLS quality upgrade via TVEmbedded or MWEB while the
                // video is already playing at the lower quality. Does not affect readyToPlay timing.
                let vrMaxH = availableFormats.map(\.height).max() ?? 0
                let preferredH =
                    settings.preferredQuality == .auto
                    ? Self.displayMaxVideoHeight()
                    : (settings.preferredQuality.maxHeight ?? 1080)
                if vrMaxH > 0 && vrMaxH < min(preferredH, 480) {
                    playerLog.notice(
                        "[AndroidVR] maxH=\(vrMaxH) < preferred \(min(preferredH, 480))p — scheduling background HLS quality upgrade"
                    )
                    let upgradeVideo = video
                    Task { [weak self] in await self?.backgroundQualityUpgrade(video: upgradeVideo) }
                }
            default:
                playerLog.notice("[BotGuardWV] ✅ adaptive streaming via minted BotGuard token — exhaustiveRetry done")
            // attemptComposition / attemptURL already called launchPhase2(webInfo). Same
            // reasoning as Path C: don't override with stale playerInfo.
            }
            return true
        }
        return false
    }

    /// Extracts a fresh HLS URL once the race has failed. Returns true if it plays.
    func playSerialWebViewHLS(video: Video, playerInfo: PlayerInfo?, cached: CachedVideoData?) async -> Bool {
        // Both race paths failed — fall back to serial WKWebView extraction in case
        // the early task returned nil (e.g. network timeout, JS player error).
        // Skip serial extraction when Path B already hit a CDN permission error — a fresh
        // extraction produces the same CDN-signed URL which will get the same 403.
        // fix235: guard cancellation before expensive serial extraction — the exhaustiveRetry
        // task may have been cancelled by a subsequent load() or stop() call.
        guard !Task.isCancelled else {
            playerLog.notice(
                "⚠️ [webView] race failed but task is cancelled — skipping serial extraction for \(video.id)")
            return false
        }
        if wkHLSPermissionDenied {
            playerLog.notice(
                "⚠️ [webView] race Path B hit CDN permission error — skipping serial extraction, going straight to client chain"
            )
        } else {
            playerLog.notice("⚠️ [webView] race failed — attempting serial WKWebView extraction")
            isLoading = true
            retryStatusMessage = "Still loading\u{2026}"
            // Use serialExtract() instead of extractHLSURL() directly: serialExtract awaits any
            // in-flight extraction (for any video) before starting a new one, preventing the
            // cross-video cancellation chain where two concurrent serial callers (for video A and
            // video B) each call extractHLSURL and cancel each other via finish(url:nil).
            let serialURL = await YouTubeWebViewHLSExtractor.shared.serialExtract(videoId: video.id)
            let nSolverSerial = YouTubeWebViewHLSExtractor.shared.extractedNSolver
            if let pot = YouTubeWebViewHLSExtractor.shared.extractedPoToken {
                await api.storeExternalPoToken(pot, for: video.id)
            }
            if let serialURL {
                if await tryWebViewHLS(serialURL, nSolver: nSolverSerial, for: video) {
                    playerLog.notice("✅ [webView] serial WKWebView HLS playing — exhaustiveRetry done")
                    if let playerInfo { launchPhase2(video: video, info: playerInfo, cached: cached) }
                    return true
                }
                playerLog.notice("⚠️ [webView] serial HLS load failed — falling through to client retry chain")
            } else {
                playerLog.notice("⚠️ [webView] serial WKWebView extraction returned nil — proceeding with client chain")
            }
        }
        return false
    }

    // MARK: - Race helpers (called from withTaskGroup in exhaustiveRetry)

    /// Path A of the exhaustiveRetry race: BotGuardWV adaptive / proxy HLS path.
    /// Waits up to 6 s for BotGuard to mint a token, then tries WEB/iOS/Android adaptive.
    /// Returns `true` if a stream reached `readyToPlay`.
    func racePathA(video: Video) async -> Bool {
        if !BotGuardWebViewRunner.shared.isReady {
            playerLog.notice("[BotGuardWV] waiting up to 6 s for minted token (race Path A)…")
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await BotGuardWebViewRunner.shared.prepare(for: video.id) }
                group.addTask { try? await Task.sleep(nanoseconds: 6_000_000_000) }
                _ = await group.next()
                group.cancelAll()
            }
        }
        guard !Task.isCancelled else { return false }
        guard BotGuardWebViewRunner.shared.isReady else {
            playerLog.notice("[BotGuardWV] not ready after 6 s wait — Path A done")
            return false
        }
        // fix9: SAPISID recovery from WKWebView propagated cookies.
        // BotGuardWebViewRunner.prepare() calls propagateWebViewCookies() which copies
        // youtube.com cookies (including SAPISID) from the WKWebView session into
        // HTTPCookieStorage.shared. On real device, the WKWebView is signed into YouTube
        // (default WKWebsiteDataStore shares cookies with the signed-in browser session)
        // so SAPISID is now in HTTPCookieStorage.shared even when AuthService couldn't get
        // it via OAuthLogin/Multilogin (openid scope missing / old token).
        // Recovering SAPISID here lets postWebSafari use SAPISIDHASH auth → YouTube returns
        // rqh=0 adaptive URLs → CDN probe passes → Path A wins instead of waiting for Path B.
        if await !api.hasSAPISID,
            let webSAPISID = HTTPCookieStorage.shared
                .cookies(for: URL(string: "https://www.youtube.com")!)?.first(where: { $0.name == "SAPISID" })?.value
        {
            await api.setSAPISID(webSAPISID)
            playerLog.notice(
                "[BotGuardWV] fix9: recovered SAPISID from WKWebView propagated cookies (len=\(webSAPISID.count))")
        }
        let webVD = BotGuardWebViewRunner.shared.webVisitorData
        // fix8: use webVD as the mintToken identifier so the minted pot= token is bound
        // to the WEB session visitorData — the same VD that will be sent in
        // fetchPlayerInfoWebWithPoToken's context.client.visitorData and X-Goog-Visitor-Id.
        // Previously, api.currentVisitorData() (iOS/TV session VD) was used as identifier,
        // causing apiVD ≠ webVD — the CDN tied the streaming URLs to the iOS session but
        // our pot= token was minted for the WEB session, causing HTTP 403 on every segment.
        // If webVD is empty (BotGuard warm-up hasn't fetched guide yet), fall back to apiVD.
        let apiVD = await api.currentVisitorData() ?? ""
        let identifier = webVD.isEmpty ? apiVD : webVD
        guard let mintedToken = await BotGuardWebViewRunner.shared.mintToken(identifier: identifier) else {
            playerLog.notice("[BotGuardWV] ⚠️ mintToken returned nil — Path A done")
            return false
        }
        await api.storeExternalPoToken(mintedToken, for: video.id)
        hasMintedPoToken = true
        playerLog.notice(
            "[BotGuardWV] ✅ minted token (len=\(mintedToken.count) webVD.len=\(webVD.count) apiVD.len=\(apiVD.count) match=\(apiVD == webVD)) — Path A racing WKWebView HLS"
        )
        guard !Task.isCancelled else { return false }
        do {
            let webInfo = try await api.fetchPlayerInfoWebWithPoToken(
                videoId: video.id, visitorData: webVD.isEmpty ? nil : webVD
            )
            let probeURL = webInfo.formats.first(where: {
                $0.mimeType.hasPrefix("video/mp4") && $0.url != nil
            })?.url
            var webProbeStatus: Int?
            if let probeURL {
                let hasRqh = probeURL.absoluteString.contains("rqh=1")
                // Only run the CDN HEAD probe when the URL has rqh=1. The probe is only
                // used to skip tryAllStreams on 403. For non-rqh=1 URLs the CDN serves
                // the stream directly — skipping the probe removes one network round-trip
                // (~0.5–1s) from Path A, helping it win the race against Path B.
                if hasRqh {
                    var req = URLRequest(
                        url: probeURL, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 1)
                    req.httpMethod = "HEAD"
                    let hasPot = probeURL.absoluteString.contains("pot=")
                    if let (_, resp) = try? await URLSession.shared.data(for: req),
                        let http = resp as? HTTPURLResponse
                    {
                        webProbeStatus = http.statusCode
                        playerLog.notice(
                            "[BotGuardWV/WEB probe] CDN HEAD: HTTP \(http.statusCode) — pot=\(hasPot ? "YES" : "NO") rqh=1"
                        )
                    }
                } else {
                    playerLog.notice("[BotGuardWV/WEB probe] skipping CDN probe — no rqh=1, proceeding directly")
                }
            }
            guard !Task.isCancelled else { return false }
            if webProbeStatus != 403,
                await tryAllStreams(video: video, info: webInfo, label: "BotGuardWV", skipMuxed: true)
            {
                playerLog.notice("[BotGuardWV] ✅ Path A won — WEB adaptive")
                return true
            } else if webProbeStatus == 403 {
                playerLog.notice("[BotGuardWV] WEB probe 403 — skipping tryAllStreams + proxy HLS in Path A")
            }
            if webProbeStatus != 403, let hlsURL = webInfo.hlsURL, let proxyURL = hlsURL.proxyURL {
                guard !Task.isCancelled else { return false }
                playerLog.notice("[BotGuardWV] trying HLS via pot= proxy (Path A)")
                let safariUA = InnerTubeClients.WebSafari.userAgent
                let potProxyLoader = YTHLSProxyLoader(ua: safariUA, poToken: mintedToken)
                let asset = AVURLAsset(url: proxyURL)
                asset.resourceLoader.setDelegate(potProxyLoader, queue: DispatchQueue.global(qos: .userInitiated))
                let proxyItem = AVPlayerItem(asset: asset)
                proxyItem.audioTimePitchAlgorithm = .spectral
                proxyItem.preferredForwardBufferDuration = 0.5
                let played = await withPlayer {
                    guard self.currentVideo?.id == video.id else { return false }
                    self.webHLSProxyLoader = potProxyLoader
                    self.player.replaceCurrentItem(with: proxyItem)
                    self.itemObserverTask?.cancel()
                    for await status in proxyItem.raceStatusStream where status == .readyToPlay {
                        playerLog.notice("[benchmark] readyToPlay — BotGuardWV/proxy-HLS — videoId=\(video.id)")
                        self.startPlayback(of: proxyItem, label: "BotGuardWV/proxy-HLS")
                        self.launchPhase2(video: video, info: webInfo)
                        return true
                    }
                    return false
                }
                if played {
                    playerLog.notice("[BotGuardWV] ✅ Path A won — proxy HLS")
                    return true
                }
                playerLog.notice(
                    "[BotGuardWV] ⚠️ proxy HLS failed: \(proxyItem.error?.localizedDescription ?? "unknown")")
            }
            guard !Task.isCancelled, webProbeStatus != 403 else { return false }
            playerLog.notice("[BotGuardWV] trying iOS adaptive with WAA minted token (Path A)")
            do {
                let iosInfo = try await api.fetchPlayerInfo(videoId: video.id)
                if await tryAllStreams(video: video, info: iosInfo, label: "BotGuardWV", skipMuxed: true) {
                    playerLog.notice("[BotGuardWV] ✅ Path A won — iOS adaptive")
                    return true
                }
            } catch {
                playerLog.notice("[BotGuardWV] ⚠️ iOS adaptive fetch failed: \(error)")
            }
            guard !Task.isCancelled else { return false }
            playerLog.notice("[BotGuardWV] trying Android adaptive with WAA minted token (Path A)")
            do {
                let androidInfo = try await api.fetchPlayerInfoAndroid(videoId: video.id)
                if await tryAllStreams(video: video, info: androidInfo, label: "BotGuardWV", skipMuxed: true) {
                    playerLog.notice("[BotGuardWV] ✅ Path A won — Android adaptive")
                    return true
                }
            } catch {
                playerLog.notice("[BotGuardWV] ⚠️ Android adaptive fetch failed: \(error)")
            }
        } catch {
            playerLog.notice("[BotGuardWV] ⚠️ WEB client fetch failed: \(error)")
        }
        playerLog.notice("[BotGuardWV] Path A exhausted — all BotGuardWV attempts failed")
        return false
    }

    /// Path B of the exhaustiveRetry race: early WKWebView HLS path.
    /// Awaits the `wkHLSEarlyTask` started in `loadAsync` (already in-flight).
    /// Returns `true` if a stream reached `readyToPlay`.
    func racePathB(video: Video) async -> Bool {
        guard let earlyTask = wkHLSEarlyTask else {
            playerLog.notice("⚠️ [webView] no earlyTask — Path B done")
            return false
        }
        playerLog.notice("⚠️ [webView] Path B awaiting early WKWebView HLS task…")
        guard let url = await earlyTask.value, !Task.isCancelled else {
            playerLog.notice("⚠️ [webView] earlyTask returned nil or cancelled — Path B done")
            return false
        }
        // fix20: Capture nSolver and poToken after earlyTask completes — the fresh
        // extraction has the up-to-date values (extractedPoToken is set at end of extractHLSURL).
        let nSolver = YouTubeWebViewHLSExtractor.shared.extractedNSolver
        let capturedPoToken = YouTubeWebViewHLSExtractor.shared.extractedPoToken
        if let pot = capturedPoToken {
            await api.storeExternalPoToken(pot, for: video.id)
            playerLog.notice("[webView] pot= token stored from WKWebView (\(pot.count) chars)")
        }
        let nInfo = nSolver.map { "\($0.unsolved)→\($0.solved)" } ?? "nil"
        playerLog.notice("⚠️ [webView] Path B got hlsManifestUrl — nSolver=\(nInfo as NSString)")
        let won = await tryWebViewHLS(url, nSolver: nSolver, poToken: capturedPoToken, for: video)
        if won { playerLog.notice("✅ [webView] Path B won — WKWebView HLS") }
        return won
    }

    /// Path C of the exhaustiveRetry race: Android VR (Oculus Quest) adaptive path.
    /// CDN-exempt from rqh=1 / pot= token requirements. Runs concurrently with Path A and B.
    /// Returns `true` if adaptive composition reached `readyToPlay`.
    func racePathC(video: Video) async -> Bool {
        guard !Task.isCancelled else { return false }
        do {
            let vrInfo = try await api.fetchPlayerInfoAndroidVR(videoId: video.id)
            if await tryAllStreams(video: video, info: vrInfo, label: "AndroidVR/race", skipMuxed: true) {
                playerLog.notice("[AndroidVR] ✅ Path C won — AndroidVR adaptive composition")
                return true
            }
        } catch {
            playerLog.notice("[AndroidVR] ⚠️ Path C fetch failed: \(error)")
        }
        playerLog.notice("[AndroidVR] Path C done — AndroidVR adaptive failed")
        return false
    }

    /// Background quality upgrade after AndroidVR wins the race at low quality (maxH < 480).
    ///
    /// Called from the `raceWon / case 2` block when AndroidVR composes at e.g. 240p for
    /// rqh=1 worst-case videos. Fires after a 700 ms stabilisation delay so the initial
    /// `readyToPlay` playback is already running. Tries:
    ///   1. TVEmbedded HLS (WEB_EMBEDDED_PLAYER — HLS for most embeddable videos)
    ///   2. MWEB HLS (m.youtube.com — no pot= for HLS, wider coverage than TVEmbedded)
    ///
    /// On success, replaces the current AVPlayerItem at the current playback position so
    /// the user sees no gap (position is saved to `savedPositionToRestore` just before
    /// calling `attemptURL`, and consumed by `attemptURL`'s `.readyToPlay` handler).
    /// On failure, stays on the AndroidVR quality silently — no error shown to the user.
    func backgroundQualityUpgrade(video: Video) async {
        // Stabilisation delay — let readyToPlay fire and playback begin before replacing the item.
        try? await Task.sleep(nanoseconds: 700_000_000)
        guard !Task.isCancelled else { return }
        // Bail if the user navigated to a different video while we were waiting.
        guard currentVideo?.id == video.id else {
            playerLog.notice("[VR→HLS/upgrade] video changed — cancelling quality upgrade")
            return
        }

        // 1. Try TVEmbedded HLS (WEB_EMBEDDED_PLAYER, nameID=56).
        do {
            let tvEmbedInfo = try await api.fetchPlayerInfoTVEmbedded(videoId: video.id)
            guard !Task.isCancelled, currentVideo?.id == video.id else { return }
            if let hlsURL = tvEmbedInfo.hlsURL {
                playerLog.notice("[VR→HLS/upgrade] TVEmbedded HLS available — upgrading from AndroidVR quality")
                // Capture position right before replacement so the stale window is minimal.
                let pos = currentTime
                if pos > 0.5 { savedPositionToRestore = pos }
                if await attemptURL(hlsURL, for: video, info: tvEmbedInfo, label: "VR→HLS/upgrade/TVEmbed") {
                    playerLog.notice("[VR→HLS/upgrade] ✅ quality upgrade via TVEmbedded HLS complete")
                    return
                }
                // attemptURL returned false — clear the now-stale saved position.
                savedPositionToRestore = nil
            }
        } catch {
            playerLog.notice("[VR→HLS/upgrade] TVEmbedded fetch failed: \(error)")
        }

        guard !Task.isCancelled, currentVideo?.id == video.id else { return }

        // 2. Try MWEB HLS (m.youtube.com — no pot= required for HLS, wider coverage).
        do {
            let mwebInfo = try await api.fetchPlayerInfoMWEB(videoId: video.id)
            guard !Task.isCancelled, currentVideo?.id == video.id else { return }
            if let hlsURL = mwebInfo.hlsURL {
                playerLog.notice("[VR→HLS/upgrade] MWEB HLS available — upgrading from AndroidVR quality")
                let pos = currentTime
                if pos > 0.5 { savedPositionToRestore = pos }
                if await attemptURL(hlsURL, for: video, info: mwebInfo, label: "VR→HLS/upgrade/MWEB") {
                    playerLog.notice("[VR→HLS/upgrade] ✅ quality upgrade via MWEB HLS complete")
                    return
                }
                savedPositionToRestore = nil
            }
        } catch {
            playerLog.notice("[VR→HLS/upgrade] MWEB fetch failed: \(error)")
        }

        // 3. Try AndroidVR adaptive (CDN-exempt rqh=1, no HLS needed).
        // Useful when muxed (360p) is playing and AndroidVR can deliver 1080p+ via adaptive
        // composition. The 2s loadTracks timeout applies — if CDN stalls we bail quickly.
        // Position is saved so the upgraded stream resumes from current playback point.
        //
        // On failure: keep availableFormats = AndroidVR's format list (so the quality picker
        // shows e.g. 1080p/720p options). Also restore isMuxedFallback = true because
        // tryAllStreams() unconditionally sets it to false via the label check. Without this
        // restoration, tapping a quality routes through reloadDASHItem (silent rqh=1 failure)
        // instead of triggering retryWith403Recovery → exhaustiveRetry.
        guard !Task.isCancelled, currentVideo?.id == video.id else { return }
        do {
            let vrInfo = try await api.fetchPlayerInfoAndroidVR(videoId: video.id)
            guard !Task.isCancelled, currentVideo?.id == video.id else { return }
            let vrPos = currentTime
            if vrPos > 0.5 { savedPositionToRestore = vrPos }
            if await tryAllStreams(
                video: video, info: vrInfo,
                label: "muxed→upgrade/AndroidVR", skipMuxed: true)
            {
                playerLog.notice("[upgrade] ✅ quality upgrade via AndroidVR adaptive complete")
                return
            }
            savedPositionToRestore = nil
            // Upgrade failed: availableFormats now has AndroidVR's list (set by attemptComposition)
            // which is correct — user can see quality options and tap to trigger a retry.
            // Restore isMuxedFallback so quality taps route to retryWith403Recovery.
            qualityManager.isMuxedFallback = true
            playerLog.notice(
                "[upgrade] AndroidVR adaptive failed — isMuxedFallback restored, \(availableFormats.count) formats visible in picker"
            )
        } catch {
            playerLog.notice("[upgrade] AndroidVR fetch failed: \(error)")
        }

        playerLog.notice("[upgrade] no quality upgrade available — staying on muxed stream")
    }
}
