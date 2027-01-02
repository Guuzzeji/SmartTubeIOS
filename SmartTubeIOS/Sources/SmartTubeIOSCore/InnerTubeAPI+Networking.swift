import CryptoKit
import Foundation
import os

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private let tubeLog = Logger(subsystem: appSubsystem, category: "InnerTube")

/// Extracts the visitor identifier embedded in a YouTube watch page.
/// YouTube currently emits either the uppercase ytcfg key or lower-camel JSON key.
func extractYouTubeVisitorData(from html: String) -> String? {
    let patterns = [
        #"\"VISITOR_DATA\"\s*:\s*\"([^\"]+)\""#,
        #"\"visitorData\"\s*:\s*\"([^\"]+)\""#,
    ]
    for pattern in patterns {
        guard let regex = try? NSRegularExpression(pattern: pattern),
            let match = regex.firstMatch(
                in: html, range: NSRange(html.startIndex..., in: html)
            ),
            let range = Range(match.range(at: 1), in: html)
        else { continue }
        let encodedValue = String(html[range])
        let quotedJSON = Data("\"\(encodedValue)\"".utf8)
        let value =
            (try? JSONDecoder().decode(String.self, from: quotedJSON))
            ?? encodedValue.replacingOccurrences(of: #"\u003d"#, with: "=")
        if !value.isEmpty { return value }
    }
    return nil
}

// MARK: - Networking

extension InnerTubeAPI {

    // MARK: - YouTube webpage session seeding

    /// Establishes the same anonymous YouTube session that current yt-dlp creates
    /// before its JS-less VisionOS player request. The watch-page response seeds
    /// youtube.com cookies and exposes visitorData required to avoid false
    /// `LOGIN_REQUIRED` bot-detection responses on otherwise public videos.
    /// Reuses the last seed (joining it while in flight) for `PlaybackTuning.visionOSSeedTTL`
    /// while `visitorData` still holds the value it produced.
    func seedVisionOSSession(videoId: String) async {
        if let seed = visionOSSeed,
            Date().timeIntervalSince(seed.startedAt) < PlaybackTuning.visionOSSeedTTL,
            let seeded = await seed.task.value, seeded == visitorData
        {
            return
        }
        let task = Task { await loadVisionOSWatchPage(videoId: videoId) }
        visionOSSeed = (task, Date())
        _ = await task.value
    }

    /// Fetches the watch page and stores its visitorData. Returns it, or nil on failure.
    private func loadVisionOSWatchPage(videoId: String) async -> String? {
        var components = URLComponents(string: "https://www.youtube.com/watch")!
        components.queryItems = [
            URLQueryItem(name: "v", value: videoId),
            URLQueryItem(name: "bpctr", value: "9999999999"),
            URLQueryItem(name: "has_verified", value: "1"),
        ]
        guard let url = components.url else { return nil }

        if let consentCookie = HTTPCookie(properties: [
            .domain: ".youtube.com",
            .path: "/",
            .name: "SOCS",
            .value: "CAI",
            .secure: true,
            .expires: Date(timeIntervalSinceNow: 365 * 24 * 60 * 60),
        ]) {
            HTTPCookieStorage.shared.setCookie(consentCookie)
        }

        var request = URLRequest(
            url: url, cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 15)
        request.setValue(InnerTubeClients.WebSafari.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        guard let (data, response) = try? await session.data(for: request),
            let http = response as? HTTPURLResponse,
            (200..<300).contains(http.statusCode),
            let html = String(data: data, encoding: .utf8)
        else { return nil }

        if let value = extractYouTubeVisitorData(from: html) {
            visitorData = value
            tubeLog.notice("VisionOS session seeded (visitorData len=\(value.count, privacy: .public))")
            return value
        }
        tubeLog.notice("VisionOS session watch page loaded without visitorData")
        return nil
    }

    // MARK: - signatureTimestamp fetch

    /// Returns the current YouTube player `signatureTimestamp` (STS), fetching and
    /// caching it from YouTube's homepage if not already stored or if the cache has
    /// expired (TTL = 1 hour). The STS is required by the TV authenticated player
    /// request to validate the player JS version — YouTube returns
    /// "The page needs to be reloaded" when it is absent or stale.
    /// Returns `nil` silently on network failure so callers can proceed without it.
    func fetchSignatureTimestampIfNeeded() async -> Int? {
        if let sts = signatureTimestamp,
            let fetchedAt = signatureTimestampFetchedAt,
            Date().timeIntervalSince(fetchedAt) < 3600
        {
            return sts
        }
        // Join an in-flight fetch: the homepage is ~1 MB and several clients ask at once.
        if let inFlight = signatureTimestampTask { return await inFlight.value }
        let task = Task { await fetchSignatureTimestamp() }
        signatureTimestampTask = task
        let sts = await task.value
        signatureTimestampTask = nil
        return sts
    }

    private func fetchSignatureTimestamp() async -> Int? {
        guard let url = URL(string: "https://www.youtube.com/") else { return nil }
        do {
            let (data, _) = try await session.data(from: url)
            // "STS" appears at byte ~606 KB in YouTube's homepage — scan the full page.
            guard let html = String(data: data, encoding: .utf8) else { return nil }
            let pattern = #""STS"\s*:\s*(\d+)"#
            guard let regex = try? NSRegularExpression(pattern: pattern),
                let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                let range = Range(match.range(at: 1), in: html),
                let sts = Int(html[range])
            else {
                tubeLog.error("⚠️ signatureTimestamp: pattern not found in homepage response")
                return nil
            }
            signatureTimestamp = sts
            signatureTimestampFetchedAt = Date()
            tubeLog.notice("Fetched signatureTimestamp (STS): \(sts, privacy: .public)")
            return sts
        } catch {
            tubeLog.error("⚠️ signatureTimestamp fetch failed: \(error)")
            return nil
        }
    }

    // MARK: - Body builders

    func makeBody(
        client: [String: Any], continuationToken: String? = nil, includeVisitorData: Bool = false,
        includePoToken: Bool = false
    ) -> [String: Any] {
        var body: [String: Any] = ["context": client]
        if let token = continuationToken {
            body["continuation"] = token
        }
        if includeVisitorData, let visitor = visitorData {
            body["visitorData"] = visitor
        }
        if includePoToken, let pot = poToken {
            body["serviceIntegrityDimensions"] = ["poToken": pot]
        }
        return body
    }

    // MARK: - Attestation

    /// Fetches a proof-of-origin attestation token via YouTube's att/get endpoint.
    /// Sends the TV client context + Bearer auth + contentBindingContext so YouTube
    /// can confirm the request originates from a legitimate TV session.
    /// The returned `attestationToken` is included as `serviceIntegrityDimensions.poToken`
    /// in subsequent TV auth player requests — YouTube may then return `hlsManifestUrl`
    /// or standard CDN adaptive URLs rather than the SABR-only streaming response.
    /// Returns nil silently on any failure so callers are unaffected.
    func fetchAttestationToken(videoId: String) async -> String? {
        guard let token = authToken else { return nil }
        // Use playerBaseURL (googleapis.com) — www.youtube.com rejects Bearer tokens
        // with 400, same as all other authenticated requests (see postTV).
        guard let url = playerBaseURL.appendingPathComponent("att/get") as URL? else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(InnerTubeClients.TV.nameID, forHTTPHeaderField: "X-YouTube-Client-Name")
        request.setValue(InnerTubeClients.TV.version, forHTTPHeaderField: "X-YouTube-Client-Version")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        activeChannel.apply(to: &request)
        request.timeoutInterval = 8
        var clientFields = (tvClientContext["client"] as? [String: Any]) ?? [:]
        if let vd = visitorData { clientFields["visitorData"] = vd }
        var body: [String: Any] = ["context": ["client": clientFields]]
        body["contentBindingContext"] = ["videoId": videoId]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        do {
            let (data, response) = try await session.data(for: request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(statusCode),
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else {
                tubeLog.notice("att/get: statusCode=\(statusCode, privacy: .public) — no JSON")
                return nil
            }
            // Log top-level keys so we can see the real field name if it differs.
            let topKeys = Array(json.keys.prefix(8))
            tubeLog.notice("att/get: HTTP \(statusCode, privacy: .public) keys: \(topKeys, privacy: .public)")
            guard let attToken = json["attestationToken"] as? String, !attToken.isEmpty else {
                tubeLog.notice("att/get: no attestationToken in response keys=\(topKeys, privacy: .public)")
                return nil
            }
            tubeLog.notice("att/get: ✅ attestationToken obtained (prefix=\(attToken.prefix(20), privacy: .public)…)")
            return attToken
        } catch {
            tubeLog.notice("att/get: failed — \(error, privacy: .public)")
            return nil
        }
    }

    // MARK: - Transport

    /// The headers that tell YouTube which of its clients is asking.
    struct ClientHeaders {
        let nameID: String
        let version: String
        var userAgent: String?
        /// Web clients on www.youtube.com send their origin; app clients on googleapis.com do not.
        var sendsOrigin = false
    }

    /// The one InnerTube POST. Every `post…` function below only describes its client.
    /// - Parameter label: Names the client in logs, e.g. `TV`.
    /// - Parameter auth: How the request is signed in, for logs only.
    /// - Parameter configure: Adds the auth and visitor headers this client needs.
    private func send(
        _ endpoint: String, base: URL, query: [URLQueryItem], client: ClientHeaders, body: [String: Any],
        label: String, auth: String = "no", configure: (inout URLRequest) -> Void = { _ in }
    ) async throws -> [String: Any] {
        guard
            var comps = URLComponents(url: base.appendingPathComponent(endpoint), resolvingAgainstBaseURL: false)
        else { throw APIError.invalidURL(endpoint) }
        if !query.isEmpty { comps.queryItems = query }
        guard let url = comps.url else { throw APIError.invalidURL(endpoint) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if client.sendsOrigin { request.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin") }
        if let userAgent = client.userAgent { request.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        request.setValue(client.nameID, forHTTPHeaderField: "X-YouTube-Client-Name")
        request.setValue(client.version, forHTTPHeaderField: "X-YouTube-Client-Version")
        configure(&request)
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let name = "/\(endpoint) [\(label)]"
        let videoId = body["videoId"] as? String ?? "-"
        tubeLog.notice(
            "POST \(name, privacy: .public) videoId=\(videoId, privacy: .public) auth=\(auth, privacy: .public)")
        let (data, response) = try await session.data(for: request)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(statusCode) else {
            let reason = Self.errorSummary(from: data)
            tubeLog.error(
                "❌ HTTP \(statusCode, privacy: .public) for \(name, privacy: .public) err=\(reason, privacy: .public)")
            throw APIError.httpError(statusCode)
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            tubeLog.error("❌ Non-dictionary JSON root for \(name, privacy: .public)")
            throw APIError.decodingError("Root JSON is not a dictionary")
        }
        if let error = json["error"] as? [String: Any] {
            let message = String(describing: error["message"] ?? error)
            tubeLog.error("❌ API error in \(name, privacy: .public): \(message, privacy: .public)")
        } else {
            let topKeys = Array(json.keys.prefix(6))
            tubeLog.notice(
                "✅ \(name, privacy: .public) HTTP \(statusCode, privacy: .public) keys: \(topKeys, privacy: .public)")
        }
        return json
    }

    /// YouTube's own error text from a failed response, or the start of the body.
    private static func errorSummary(from data: Data) -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let error = json["error"] as? [String: Any]
        else { return String(data: data.prefix(120), encoding: .utf8) ?? "(non-utf8)" }
        let message = (error["message"] as? String ?? "").prefix(120)
        return "code=\(error["code"] ?? "") status=\(error["status"] ?? "") msg=\(message)"
    }

    private var keyQuery: [URLQueryItem] { [URLQueryItem(name: "key", value: apiKey)] }

    private var iOSHeaders: ClientHeaders {
        ClientHeaders(
            nameID: InnerTubeClients.iOS.nameID, version: InnerTubeClients.iOS.version, userAgent: iosUserAgent)
    }

    /// Player requests use the iOS client UA, googleapis.com base, and no auth header.
    func postPlayer(body: [String: Any]) async throws -> [String: Any] {
        try await send(
            "player", base: playerBaseURL, query: keyQuery, client: iOSHeaders, body: body, label: "iOS")
    }

    /// Authenticated iOS client player request on youtubei.googleapis.com.
    /// Like `postPlayer` but adds a Bearer auth header when an auth token is available.
    /// YouTube may return non-rqh=1 stream URLs and an HLS manifest for authenticated
    /// iOS requests that it withholds from unauthenticated ones (e.g. embed-disabled videos).
    /// Falls back to `postPlayer` (unauthenticated) if no token is stored.
    func postPlayerAuthenticated(body: [String: Any]) async throws -> [String: Any] {
        guard let token = authToken else {
            return try await postPlayer(body: body)
        }
        // Mirrors postTV: Bearer auth on googleapis.com does not require ?key=.
        return try await send(
            "player", base: playerBaseURL, query: [], client: iOSHeaders, body: body, label: "iOS, auth",
            auth: "Bearer"
        ) { request in
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            activeChannel.apply(to: &request)
        }
    }

    /// Android VR (Oculus Quest, nameID=28) player request on www.youtube.com. Per yt-dlp research,
    /// this client is exempt from the rqh=1 PO-token enforcement that affects standard Android and
    /// iOS adaptive streams.
    /// - The Origin header is required: without it YouTube returns a bot-detection LOGIN_REQUIRED.
    /// - X-Goog-Visitor-Id comes from earlier TVAuth/iOS responses. yt-dlp gets it from the watch
    ///   page; without one YouTube may also return a bot-detection response.
    /// - It uses the shared session, so cookies from earlier responses are sent too.
    func postAndroidVR(body: [String: Any]) async throws -> [String: Any] {
        // yt-dlp android_vr uses the TV/Android API key (same value). nosec: published in yt-dlp.
        let vrApiKey = "AIzaSyDCU8mBbAkSfXX4txZFpEpPEBoAOUMCxkU"  // gitleaks:allow
        return try await send(
            "player", base: baseURL,
            query: [URLQueryItem(name: "key", value: vrApiKey), URLQueryItem(name: "prettyPrint", value: "false")],
            client: ClientHeaders(
                nameID: InnerTubeClients.AndroidVR.nameID, version: InnerTubeClients.AndroidVR.version,
                userAgent: InnerTubeClients.AndroidVR.userAgent, sendsOrigin: true),
            body: body, label: "AndroidVR", configure: applyVisitorID)
    }

    /// visionOS player transport mirrored from current yt-dlp: www.youtube.com,
    /// public web API key, client 101 headers, and no OAuth/PO token.
    func postVisionOS(body: [String: Any]) async throws -> [String: Any] {
        try await send(
            "player", base: baseURL, query: keyQuery + [URLQueryItem(name: "prettyPrint", value: "false")],
            client: ClientHeaders(
                nameID: InnerTubeClients.VisionOS.nameID, version: InnerTubeClients.VisionOS.version,
                userAgent: InnerTubeClients.VisionOS.userAgent, sendsOrigin: true),
            body: body, label: "VisionOS", configure: applyVisitorID)
    }

    /// Android client player request — used for download URL resolution.
    /// Android client headers use googleapis.com like iOS, but with Android UA/client IDs.
    func postAndroid(endpoint: String, body: [String: Any]) async throws -> [String: Any] {
        try await send(
            endpoint, base: playerBaseURL, query: keyQuery,
            client: ClientHeaders(
                nameID: InnerTubeClients.Android.nameID, version: InnerTubeClients.Android.version,
                userAgent: InnerTubeClients.Android.userAgent),
            body: body, label: "Android")
    }

    func post(endpoint: String, body: [String: Any], useAuth: Bool = false) async throws -> [String: Any] {
        let token = useAuth ? authToken : nil
        return try await send(
            endpoint, base: baseURL, query: token == nil ? keyQuery : [],
            client: ClientHeaders(
                nameID: InnerTubeClients.Web.nameID, version: InnerTubeClients.Web.version, sendsOrigin: true),
            body: body, label: "WEB", auth: token == nil ? "no" : "Bearer"
        ) { request in
            guard let token else { return }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            activeChannel.apply(to: &request)
        }
    }

    /// WEB_CREATOR (YouTube Studio) player request.
    /// Per yt-dlp documentation, this client is exempt from rqh=1 CDN enforcement —
    /// adaptive stream URLs returned do NOT require a pot= proof-of-origin token.
    /// Uses nameID=62 so YouTube identifies the request as the Studio creator client.
    ///
    /// Endpoint: www.youtube.com (same as MWEB/WebSafari — WEB_CREATOR is a web client).
    /// Auth: SAPISIDHASH when available (computed from the SAPISID cookie obtained via
    ///   the OAuthLogin/MergeSession flow after TV device sign-in).
    ///   • googleapis.com + Bearer → HTTP 400 INVALID_ARGUMENT (WEB_CREATOR not supported there)
    ///   • www.youtube.com + Bearer → HTTP 400 (expects SAPISID, not OAuth2 Bearer)
    ///   • www.youtube.com + SAPISIDHASH → 200 with rqh=0 adaptive streams ✓
    ///   • www.youtube.com + no auth → 200 + LOGIN_REQUIRED (no streamingData)
    func postWebCreator(body: [String: Any]) async throws -> [String: Any] {
        // Chrome desktop UA — WEB_CREATOR is identified as a studio/web client.
        let userAgent =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36,gzip(gfe)"
        let auth = webAuth(allowBearer: true)
        return try await send(
            "player", base: baseURL, query: keyQuery,
            client: ClientHeaders(
                nameID: InnerTubeClients.WebCreator.nameID, version: InnerTubeClients.WebCreator.version,
                userAgent: userAgent, sendsOrigin: true),
            body: body, label: "WebCreator", auth: auth.name
        ) { apply(auth, to: &$0) }
    }

    /// WEB_EMBEDDED_PLAYER (nameID=56) player request on www.youtube.com.
    /// Replaced the deprecated TVHTML5_SIMPLY_EMBEDDED_PLAYER (nameID=85) which YouTube
    /// blocked in 2026. Uses client headers matching nameID=56 / version from InnerTubeClients.
    /// It is a web client: a browser UA makes YouTube treat the request as a legitimate iframe
    /// embed and return hlsManifestUrl in streamingData.
    func postTVEmbedded(body: [String: Any]) async throws -> [String: Any] {
        try await send(
            "player", base: baseURL, query: keyQuery,
            client: ClientHeaders(
                nameID: InnerTubeClients.TVEmbedded.nameID, version: InnerTubeClients.TVEmbedded.version,
                userAgent: InnerTubeClients.Web.userAgent, sendsOrigin: true),
            body: body, label: "TVEmbedded")
    }

    /// MWEB (m.youtube.com, iPad Safari, nameID=2) player request on www.youtube.com.
    /// Uses the mobile web client which per yt-dlp does not require a PO Token for HLS
    /// (`required=False`) and has no embed restriction — returns `hlsManifestUrl` for a
    /// wider set of videos than WEB_EMBEDDED_PLAYER.
    /// No auth: www.youtube.com uses cookies, and a Bearer token causes HTTP 400.
    func postMWEB(body: [String: Any]) async throws -> [String: Any] {
        try await send(
            "player", base: baseURL, query: keyQuery,
            client: ClientHeaders(
                nameID: InnerTubeClients.MWEB.nameID, version: InnerTubeClients.MWEB.version,
                userAgent: InnerTubeClients.MWEB.userAgent, sendsOrigin: true),
            body: body, label: "MWEB")
    }

    /// WEB client with macOS Safari UA — mirrors yt-dlp's `web_safari` client (nameID=1).
    /// Unlike the Chrome-UA WEB client, this returns `hlsManifestUrl` for non-embeddable
    /// videos. Uses the same www.youtube.com endpoint as postMWEB.
    ///
    /// fix9: with SAPISID (recovered from WKWebView cookies) YouTube returns rqh=0 adaptive URLs
    /// that the CDN serves without pot= enforcement.
    /// - Parameter visitorIdOverride: The visitor ID from the WKWebView guide call. It must match
    ///   `context.client.visitorData` in the body and the minted pot= token's identifier.
    /// - Parameter allowBearerFallback: For playback, www.youtube.com rejects the TV device-code
    ///   Bearer token with HTTP 400 (PR #129). Only the tracking-URL fetch opts in, where a 400
    ///   just means no account-bound URLs rather than broken playback.
    /// - Parameter anonymous: The stream pipeline keeps /player signed out (plan Phase 3b step 5).
    func postWebSafari(
        body: [String: Any], visitorIdOverride: String? = nil, allowBearerFallback: Bool = false,
        anonymous: Bool = false
    ) async throws -> [String: Any] {
        let auth = anonymous ? WebAuth.none : webAuth(allowBearer: allowBearerFallback)
        let visitorID = visitorIdOverride ?? visitorData
        return try await send(
            "player", base: baseURL, query: keyQuery,
            client: ClientHeaders(
                nameID: InnerTubeClients.WebSafari.nameID, version: InnerTubeClients.WebSafari.version,
                userAgent: InnerTubeClients.WebSafari.userAgent, sendsOrigin: true),
            body: body, label: "WebSafari", auth: auth.name
        ) { request in
            apply(auth, to: &request)
            if let visitorID { request.setValue(visitorID, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        }
    }

    /// WEB client (nameID=1) on www.youtube.com authenticated with Bearer + X-Goog-AuthUser:0.
    /// Mirrors yt-dlp's `web` OAuth client pattern — for signed-in users YouTube returns
    /// adaptive stream URLs without `rqh=1`, so no PO token is needed.
    /// Throws `APIError.notAuthenticated` when no `authToken` is present.
    func postWebAuthenticated(body: [String: Any]) async throws -> [String: Any] {
        guard let token = authToken else { throw APIError.notAuthenticated }
        return try await send(
            "player", base: baseURL, query: keyQuery,
            client: ClientHeaders(
                nameID: InnerTubeClients.Web.nameID, version: InnerTubeClients.Web.version,
                userAgent: InnerTubeClients.Web.userAgent, sendsOrigin: true),
            body: body, label: "WebAuth", auth: "Bearer"
        ) { request in
            apply(.bearer(token), to: &request)
            applyVisitorID(to: &request)
        }
    }

    /// Unauthenticated TVHTML5 browse on www.youtube.com.
    /// FE* category browse IDs (FEgaming, FEmusic, …) require the TVHTML5
    /// client format but return 400 on youtubei.googleapis.com without a valid auth token.
    /// Posting to www.youtube.com with TV client headers resolves this.
    func postTVCategory(endpoint: String, body: [String: Any]) async throws -> [String: Any] {
        try await send(
            endpoint, base: baseURL, query: keyQuery,
            client: ClientHeaders(
                nameID: InnerTubeClients.TV.nameID, version: InnerTubeClients.TV.version, sendsOrigin: true),
            body: body, label: "TV-category")
    }

    /// Authenticated InnerTube endpoint — TVHTML5 client on youtubei.googleapis.com.
    /// Required for subscriptions, history, playlists, and personalised home: the OAuth
    /// token issued by the TV device-code flow is matched to this client. The WEB client
    /// on www.youtube.com rejects Bearer tokens (returns 400).
    ///
    /// Android alignment: when Bearer token is present, no ?key= param is sent
    /// (mirrors RetrofitOkHttpHelper — authHeaders non-empty → skip key, apply Bearer headers).
    /// When unauthenticated, the WEB key is used as on all other clients.
    /// - Parameter explicitBearerToken: Lets callers bypass actor state and supply a token directly.
    func postTV(
        endpoint: String,
        body: [String: Any],
        useAuth: Bool = true,
        explicitBearerToken: String? = nil
    ) async throws -> [String: Any] {
        let token = explicitBearerToken ?? (useAuth ? authToken : nil)
        return try await send(
            endpoint, base: playerBaseURL, query: token == nil ? keyQuery : [],
            client: ClientHeaders(nameID: InnerTubeClients.TV.nameID, version: InnerTubeClients.TV.version),
            body: body, label: "TV", auth: token == nil ? "no" : "Bearer"
        ) { request in
            guard let token else { return }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            activeChannel.apply(to: &request)
        }
    }

    // MARK: - Web sign-in headers

    /// The ways www.youtube.com accepts a signed-in web client, as in yt-dlp.
    private enum WebAuth {
        case none
        case sapisid(String)
        case bearer(String)

        var name: String {
            switch self {
            case .none: "no"
            case .sapisid: "SAPISIDHASH"
            case .bearer: "Bearer+AuthUser"
            }
        }
    }

    private func webAuth(allowBearer: Bool) -> WebAuth {
        if let sapisid { return .sapisid(sapisid) }
        if allowBearer, let authToken { return .bearer(authToken) }
        return .none
    }

    private func apply(_ auth: WebAuth, to request: inout URLRequest) {
        switch auth {
        case .none: return
        case .sapisid(let sid):
            request.setValue(InnerTubeAPI.sapisidhash(sapisid: sid), forHTTPHeaderField: "Authorization")
            request.setValue("1", forHTTPHeaderField: "X-Origin")
        case .bearer(let token):
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("0", forHTTPHeaderField: "X-Goog-AuthUser")
        }
        activeChannel.apply(to: &request)
    }

    private func applyVisitorID(to request: inout URLRequest) {
        if let visitorData { request.setValue(visitorData, forHTTPHeaderField: "X-Goog-Visitor-Id") }
    }
}

// MARK: - SAPISIDHASH helper

extension InnerTubeAPI {

    /// Computes the SAPISIDHASH Authorization header value for www.youtube.com web-client requests.
    ///
    /// Format: `SAPISIDHASH {timestamp}_{sha1("{timestamp} {SAPISID} {origin}")}`
    ///
    /// This is the auth scheme used by YouTube's web frontend and mirrored by yt-dlp.
    /// Pass the result directly as the `Authorization` header value.
    static func sapisidhash(
        sapisid: String,
        origin: String = "https://www.youtube.com"
    ) -> String {
        let ts = Int(Date().timeIntervalSince1970)
        let payload = "\(ts) \(sapisid) \(origin)"
        let digest = Insecure.SHA1.hash(data: Data(payload.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "SAPISIDHASH \(ts)_\(hex)"
    }
}
