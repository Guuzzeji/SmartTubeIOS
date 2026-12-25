import Foundation
import Testing

@testable import SmartTubeIOS
@testable import SmartTubeIOSCore

// MARK: - QA-023 / QA-055: subscribed channels from the FEsubscriptions side tabs

/// Trimmed from a real TVHTML5 FEsubscriptions response: "All", two recent-upload tabs,
/// the "A-Z" divider, then the alphabetical list that repeats the recent ones.
private func subscriptionsResponse() -> [String: Any] {
    func tab(_ title: String, params: String, thumb: String) -> [String: Any] {
        [
            "tabRenderer": [
                "title": title,
                "thumbnail": ["thumbnails": [["url": thumb + "=s48"], ["url": thumb + "=s176"]]],
                "endpoint": ["browseEndpoint": ["browseId": "FEsubscriptions", "params": params]],
            ]
        ]
    }
    let linus = tab(
        "Linus Tech Tips", params: "igMaChhVQ1h1cVNCbEhBRTZYdy15ZUpBMFR1bnc%3D",
        thumb: "//yt3.googleusercontent.com/ltt")
    let togi = tab(
        "TOGI", params: "igMaChhVQ2IyeTNmQUIwbXQ2Q2hrN2ZUa283ZWc%3D", thumb: "https://yt3.ggpht.com/togi")
    let tabs: [[String: Any]] = [
        ["tabRenderer": ["title": "All", "endpoint": ["browseEndpoint": ["browseId": "FEsubscriptions"]]]],
        linus,
        togi,
        ["tabRenderer": ["title": "A-Z", "unselectable": true]],
        linus,
        togi,
    ]
    return [
        "contents": [
            "tvBrowseRenderer": [
                "content": [
                    "tvSecondaryNavRenderer": ["sections": [["tvSecondaryNavSectionRenderer": ["tabs": tabs]]]]
                ]
            ]
        ]
    ]
}

@Suite("Subscribed channels — FEsubscriptions tabs")
struct SubscriptionTabsParsingTests {

    @Test("should list every channel tab once, skipping All and the A-Z divider")
    func parsesTabs() async {
        let channels = await InnerTubeAPI().parseSubscriptionTabs(from: subscriptionsResponse())
        #expect(channels.map(\.id) == ["UCXuqSBlHAE6Xw-yeJA0Tunw", "UCb2y3fAB0mt6Chk7fTko7eg"])
        #expect(channels.map(\.title) == ["Linus Tech Tips", "TOGI"])
        #expect(channels.allSatisfy { $0.isSubscribed })
    }

    @Test("should keep the largest avatar and make protocol-relative URLs https")
    func parsesAvatars() async {
        let channels = await InnerTubeAPI().parseSubscriptionTabs(from: subscriptionsResponse())
        #expect(channels.first?.thumbnailURL?.absoluteString == "https://yt3.googleusercontent.com/ltt=s176")
        #expect(channels.last?.thumbnailURL?.absoluteString == "https://yt3.ggpht.com/togi=s176")
    }

    @Test("should return nothing for a response without side tabs, so the fallbacks run")
    func emptyWithoutTabs() async {
        #expect(await InnerTubeAPI().parseSubscriptionTabs(from: ["contents": [:]]).isEmpty)
    }

    @Test("should read the channel ID out of the percent-encoded protobuf params")
    func decodesParams() {
        #expect(
            InnerTubeAPI.channelID(fromTabParams: "igMaChhVQ1h1cVNCbEhBRTZYdy15ZUpBMFR1bnc%3D")
                == "UCXuqSBlHAE6Xw-yeJA0Tunw")
        #expect(InnerTubeAPI.channelID(fromTabParams: "not base64!") == nil)
    }
}

// MARK: - QA-023: the open Channels list hears about subscribe/unsubscribe

@Suite("Account Subscription Store — seeding")
@MainActor
struct AccountSubscriptionSeedTests {

    @Test("should seed once from a fetched list so later marks change channelIds")
    func seedThenMark() {
        let store = AccountSubscriptionStore()
        store.seedIfNeeded([])
        #expect(store.channelIds == nil)
        store.seedIfNeeded([Channel(id: "UCa", title: "A")])
        store.seedIfNeeded([Channel(id: "UCz", title: "Z")])
        #expect(store.channelIds == ["UCa"])
        store.mark("UCb", subscribed: true)
        store.mark("UCa", subscribed: false)
        #expect(store.channelIds == ["UCb"])
    }
}

// MARK: - QA-059: account email

@Suite("Account email — accounts_list")
@MainActor
struct AccountEmailTests {

    /// Shape of a real accounts_list response: a Brand Account, then the selected primary.
    private static let response: [String: Any] = [
        "contents": [
            [
                "accountSectionListRenderer": [
                    "contents": [
                        [
                            "accountItemSectionRenderer": [
                                "contents": [
                                    [
                                        "accountItem": [
                                            "accountName": ["simpleText": "Brand"], "isSelected": false,
                                            "channelHandle": ["simpleText": "@brand"],
                                        ]
                                    ],
                                    [
                                        "accountItem": [
                                            "accountName": ["simpleText": "Primary"], "isSelected": true,
                                            "accountByline": ["simpleText": "someone@example.com"],
                                            "channelHandle": ["simpleText": "@primary"],
                                        ]
                                    ],
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
    ]

    @Test("should read the email from the selected account's byline")
    func readsEmail() throws {
        let auth = AuthService(tokenManager: TokenManager(keychain: InMemoryKeychain()))
        let item = try #require(auth.extractAccountItem(from: Self.response))
        #expect(AuthService.email(fromAccountItem: item) == "someone@example.com")
    }

    @Test("should not treat a handle or a missing byline as an email")
    func ignoresNonEmail() {
        #expect(AuthService.email(fromAccountItem: ["channelHandle": ["simpleText": "@brand"]]) == nil)
        #expect(AuthService.email(fromAccountItem: ["accountByline": ["runs": [["text": "@brand"]]]]) == nil)
        #expect(
            AuthService.email(fromAccountItem: ["accountByline": ["runs": [["text": "a@b.c"]]]]) == "a@b.c")
    }

    @Test("should persist the email with the account across launches")
    func persistsEmail() async {
        let keychain = InMemoryKeychain()
        let first = TokenManager(keychain: keychain)
        await first.setToken(
            access: "tok", refresh: "ref", expiry: nil, accountName: "Primary", avatarURL: nil,
            email: "someone@example.com")
        let relaunched = TokenManager(keychain: keychain)
        #expect(relaunched.initialSnapshot.accountEmail == "someone@example.com")
        #expect(relaunched.initialSnapshot.accounts.first?.email == "someone@example.com")
    }
}

// MARK: - QA-051 / QA-009: cancelling sign-in never drops an in-flight token response

@Suite("Device-code poll cancellation")
@MainActor
struct DeviceCodePollCancelTests {

    /// `isCancelled` records a `cancel()` call whether or not the task already finished.
    private static func pendingPoll() -> Task<Void, Never> { Task {} }

    @Test("should keep an in-flight poll running and only retire its device code")
    func inFlightPollSurvivesCancel() {
        let auth = AuthService(tokenManager: TokenManager(keychain: InMemoryKeychain()))
        let poll = Self.pendingPoll()
        auth.pollTask = poll
        auth.currentDeviceCode = "code"
        auth.isPollRequestInFlight = true
        auth.cancelSignIn()
        #expect(!poll.isCancelled)
        #expect(auth.currentDeviceCode == nil)
        poll.cancel()
    }

    @Test("should cancel a poll that is between requests")
    func idlePollIsCancelled() {
        let auth = AuthService(tokenManager: TokenManager(keychain: InMemoryKeychain()))
        let poll = Self.pendingPoll()
        auth.pollTask = poll
        auth.currentDeviceCode = "code"
        auth.cancelSignIn()
        #expect(poll.isCancelled)
    }
}
