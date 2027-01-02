import Foundation
import Testing

@testable import SmartTubeIOS
@testable import SmartTubeIOSCore

@Suite("Request safety")
struct RequestSafetyTests {
    @Test(
        "YouTube cookies go to YouTube's video servers only",
        arguments: [
            ("https://rr1---sn-abc.googlevideo.com/videoplayback", true),
            ("https://manifest.googlevideo.com/api/manifest", true),
            ("https://googlevideo.com/", true),
            ("https://GoogleVideo.com/", true),
            ("https://googlevideo.com.example.org/", false),
            ("https://notgooglevideo.com/", false),
            ("https://example.org/googlevideo.com", false),
            ("http://manifest.googlevideo.com/", false),
        ])
    func googleVideoHost(address: String, expected: Bool) throws {
        #expect(try #require(URL(string: address)).isGoogleVideo == expected)
    }

    @Test(
        "Shared http links are fetched over https",
        arguments: [
            ("http://bit.ly/abc?x=1", "https://bit.ly/abc?x=1"),
            ("http://example.org:80/a", "https://example.org/a"),
            ("https://example.org/a", "https://example.org/a"),
            ("smarttube://seek/3", "smarttube://seek/3"),
        ])
    func securedLinks(address: String, expected: String) throws {
        #expect(URLVideoResolver.secured(try #require(URL(string: address))).absoluteString == expected)
    }

    @MainActor
    @Test("Form values keep reserved characters")
    func formEncoding() throws {
        let data = try #require(
            AuthService(tokenManager: TokenManager(keychain: InMemoryKeychain())).formEncode(["token": "1//a+b&c=d e%é"]
            ))
        #expect(String(bytes: data, encoding: .utf8) == "token=1%2F%2Fa%2Bb%26c%3Dd%20e%25%C3%A9")
    }
}
