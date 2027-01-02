import Foundation
import Testing

@testable import SmartTubeIOSCore

private final class TransportStubURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var requests: [URLRequest] = []
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var body = "{\"ok\":true}"

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.append(request)
        guard let url = request.url,
            let response = HTTPURLResponse(
                url: url, statusCode: Self.status, httpVersion: "HTTP/1.1", headerFields: nil)
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// Pins what each InnerTube client sends. YouTube rejects or downgrades a request whose host, key
/// or headers do not fit its client, and nothing else in the app would show that.
@Suite("InnerTube transport", .serialized)
struct InnerTubeTransportTests {
    private static let webKey = "key=web"
    private static let origin = "https://www.youtube.com"

    private func makeAPI(signedIn: Bool, sapisid: String? = nil) async -> InnerTubeAPI {
        TransportStubURLProtocol.requests = []
        TransportStubURLProtocol.status = 200
        TransportStubURLProtocol.body = "{\"ok\":true}"
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TransportStubURLProtocol.self]
        let channel = ActiveChannel()
        channel.set(pageId: "page-1")
        let api = InnerTubeAPI(
            authToken: signedIn ? "tok" : nil, session: URLSession(configuration: config), activeChannel: channel)
        await api.setSAPISID(sapisid)
        await api.setVisitorDataForTest("visitor")
        return api
    }

    /// One line per request: host, path, query and every header that YouTube looks at.
    private func describe(_ request: URLRequest, apiKey: String) -> String {
        let url = request.url
        let query = (url?.query() ?? "-").replacingOccurrences(of: "key=\(apiKey)", with: Self.webKey)
        var headers = request.allHTTPHeaderFields ?? [:]
        if let auth = headers["Authorization"], auth.hasPrefix("SAPISIDHASH") {
            headers["Authorization"] = "SAPISIDHASH"
        }
        let shown = [
            "Authorization", "Origin", "X-Origin", "X-Goog-AuthUser", "X-Goog-Pageid", "X-Goog-Visitor-Id",
            "X-YouTube-Client-Name", "X-YouTube-Client-Version", "User-Agent", "Content-Type",
        ]
        .compactMap { name in headers[name].map { "\(name)=\($0)" } }
        return ([request.httpMethod ?? "", url?.host() ?? "", url?.path() ?? "", query] + shown)
            .joined(separator: " | ")
    }

    private func record(
        _ api: InnerTubeAPI, _ send: @Sendable (isolated InnerTubeAPI) async throws -> Void
    ) async throws -> String {
        TransportStubURLProtocol.requests = []
        try await send(api)
        let request = try #require(TransportStubURLProtocol.requests.first)
        return describe(request, apiKey: await api.apiKey)
    }

    private func line(
        _ host: String, _ path: String, query: String = Self.webKey, _ headers: [String], client: (String, String),
        userAgent: String?
    ) -> String {
        var parts = ["POST", host, "/youtubei/v1/\(path)", query] + headers
        parts += ["X-YouTube-Client-Name=\(client.0)", "X-YouTube-Client-Version=\(client.1)"]
        if let userAgent { parts.append("User-Agent=\(userAgent)") }
        return (parts + ["Content-Type=application/json"]).joined(separator: " | ")
    }

    private let app = "youtubei.googleapis.com"
    private let web = "www.youtube.com"
    private let bearer = ["Authorization=Bearer tok", "X-Goog-Pageid=page-1"]
    private let webBearer = [
        "Authorization=Bearer tok", "Origin=https://www.youtube.com", "X-Goog-AuthUser=0", "X-Goog-Pageid=page-1",
    ]
    private let webCookie = [
        "Authorization=SAPISIDHASH", "Origin=https://www.youtube.com", "X-Origin=1", "X-Goog-Pageid=page-1",
    ]
    private let webOnly = ["Origin=https://www.youtube.com"]
    private let visitor = "X-Goog-Visitor-Id=visitor"

    @Test("App clients use googleapis.com without an origin")
    func appClients() async throws {
        typealias Clients = InnerTubeClients
        let out = await makeAPI(signedIn: false)
        let signedIn = await makeAPI(signedIn: true)
        let ios = (Clients.iOS.nameID, Clients.iOS.version)
        let iosUA = await out.iosUserAgent
        let tv = (Clients.TV.nameID, Clients.TV.version)

        #expect(
            try await record(out) { _ = try await $0.postPlayer(body: [:]) }
                == line(app, "player", [], client: ios, userAgent: iosUA))
        #expect(
            try await record(out) { _ = try await $0.postPlayerAuthenticated(body: [:]) }
                == line(app, "player", [], client: ios, userAgent: iosUA))
        #expect(
            try await record(signedIn) { _ = try await $0.postPlayerAuthenticated(body: [:]) }
                == line(app, "player", query: "-", bearer, client: ios, userAgent: iosUA))
        #expect(
            try await record(out) { _ = try await $0.postAndroid(endpoint: "player", body: [:]) }
                == line(
                    app, "player", [], client: (Clients.Android.nameID, Clients.Android.version),
                    userAgent: Clients.Android.userAgent))
        #expect(
            try await record(out) { _ = try await $0.postTV(endpoint: "browse", body: [:]) }
                == line(app, "browse", [], client: tv, userAgent: nil))
        #expect(
            try await record(signedIn) { _ = try await $0.postTV(endpoint: "browse", body: [:]) }
                == line(app, "browse", query: "-", bearer, client: tv, userAgent: nil))
        #expect(
            try await record(signedIn) { _ = try await $0.postTV(endpoint: "browse", body: [:], useAuth: false) }
                == line(app, "browse", [], client: tv, userAgent: nil))
    }

    @Test("Web clients use www.youtube.com with an origin")
    func webClients() async throws {
        typealias Clients = InnerTubeClients
        let api = await makeAPI(signedIn: true)
        let vrKey = "key=AIzaSyDCU8mBbAkSfXX4txZFpEpPEBoAOUMCxkU&prettyPrint=false"  // gitleaks:allow

        #expect(
            try await record(api) { _ = try await $0.postAndroidVR(body: [:]) }.replacingOccurrences(
                of: Self.webKey + "&", with: "key=AIzaSyDCU8mBbAkSfXX4txZFpEpPEBoAOUMCxkU&")  // gitleaks:allow
                == line(
                    web, "player", query: vrKey, webOnly + [visitor],
                    client: (Clients.AndroidVR.nameID, Clients.AndroidVR.version),
                    userAgent: Clients.AndroidVR.userAgent))
        #expect(
            try await record(api) { _ = try await $0.postVisionOS(body: [:]) }
                == line(
                    web, "player", query: Self.webKey + "&prettyPrint=false", webOnly + [visitor],
                    client: (Clients.VisionOS.nameID, Clients.VisionOS.version), userAgent: Clients.VisionOS.userAgent))
        #expect(
            try await record(api) { _ = try await $0.postTVEmbedded(body: [:]) }
                == line(
                    web, "player", webOnly, client: (Clients.TVEmbedded.nameID, Clients.TVEmbedded.version),
                    userAgent: Clients.Web.userAgent))
        #expect(
            try await record(api) { _ = try await $0.postMWEB(body: [:]) }
                == line(
                    web, "player", webOnly, client: (Clients.MWEB.nameID, Clients.MWEB.version),
                    userAgent: Clients.MWEB.userAgent))
        #expect(
            try await record(api) { _ = try await $0.postTVCategory(endpoint: "browse", body: [:]) }
                == line(web, "browse", webOnly, client: (Clients.TV.nameID, Clients.TV.version), userAgent: nil))
        #expect(
            try await record(api) { _ = try await $0.post(endpoint: "next", body: [:]) }
                == line(web, "next", webOnly, client: (Clients.Web.nameID, Clients.Web.version), userAgent: nil))
        #expect(
            try await record(api) { _ = try await $0.post(endpoint: "next", body: [:], useAuth: true) }
                == line(
                    web, "next", query: "-", [bearer[0]] + webOnly + [bearer[1]],
                    client: (Clients.Web.nameID, Clients.Web.version), userAgent: nil))
        #expect(
            try await record(api) { _ = try await $0.postWebAuthenticated(body: [:]) }
                == line(
                    web, "player", webBearer + [visitor], client: (Clients.Web.nameID, Clients.Web.version),
                    userAgent: Clients.Web.userAgent))
    }

    @Test("Studio and Safari clients prefer the cookie, then the token")
    func webAuth() async throws {
        typealias Clients = InnerTubeClients
        let studio = (Clients.WebCreator.nameID, Clients.WebCreator.version)
        let studioUA =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36,gzip(gfe)"
        let safari = (Clients.WebSafari.nameID, Clients.WebSafari.version)
        let safariUA = Clients.WebSafari.userAgent

        for (signedIn, cookie, headers) in [(true, "sid", webCookie), (true, nil, webBearer), (false, nil, webOnly)] {
            let api = await makeAPI(signedIn: signedIn, sapisid: cookie)
            #expect(
                try await record(api) { _ = try await $0.postWebCreator(body: [:]) }
                    == line(web, "player", headers, client: studio, userAgent: studioUA))
            #expect(
                try await record(api) { _ = try await $0.postWebSafari(body: [:], allowBearerFallback: true) }
                    == line(web, "player", headers + [visitor], client: safari, userAgent: safariUA))
            #expect(
                try await record(api) {
                    _ = try await $0.postWebSafari(body: [:], visitorIdOverride: "other", anonymous: true)
                }
                    == line(
                        web, "player", webOnly + ["X-Goog-Visitor-Id=other"], client: safari, userAgent: safariUA))
        }
        let tokenOnly = await makeAPI(signedIn: true)
        #expect(
            try await record(tokenOnly) { _ = try await $0.postWebSafari(body: [:]) }
                == line(web, "player", webOnly + [visitor], client: safari, userAgent: safariUA))
    }

    @Test("A failed response throws its HTTP status; a non-object body is a decoding error")
    func failures() async throws {
        let api = await makeAPI(signedIn: false)
        TransportStubURLProtocol.status = 403
        await #expect {
            _ = try await record(api) { _ = try await $0.postMWEB(body: [:]) }
        } throws: { error in
            if case APIError.httpError(403) = error { true } else { false }
        }
        TransportStubURLProtocol.status = 200
        TransportStubURLProtocol.body = "[1]"
        await #expect {
            _ = try await record(api) { _ = try await $0.postMWEB(body: [:]) }
        } throws: { error in
            if case APIError.decodingError = error { true } else { false }
        }
    }
}

extension InnerTubeAPI {
    fileprivate func setVisitorDataForTest(_ value: String) { visitorData = value }
}
