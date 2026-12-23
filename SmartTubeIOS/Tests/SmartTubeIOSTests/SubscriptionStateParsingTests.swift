import Foundation
import Testing

@testable import SmartTubeIOSCore

/// Trimmed TVHTML5 `/next` shapes (signed in), as read by Android SmartTube's
/// `VideoOwnerItem.isSubscribed()`.
@Suite("Subscription state parsing")
struct SubscriptionStateParsingTests {
    private func json(_ string: String) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(string.utf8)) as? [String: Any])
    }

    @Test("reads the owner's subscribe button and ignores other channels' buttons")
    func ownerSubscribed() async throws {
        let response = try json(
            """
            {"contents": {"singleColumnWatchNextResults": {"pivot": {"sectionListRenderer": {"contents": [
              {"tileRenderer": {"menu": {"subscribeButtonRenderer": {"channelId": "UCother", "subscribed": false}}}}
            ]}}, "results": {"results": {"contents": [{"itemSectionRenderer": {"contents": [
              {"videoMetadataRenderer": {"owner": {"videoOwnerRenderer": {
                "navigationEndpoint": {"browseEndpoint": {"browseId": "UCowner"}},
                "subscribeButton": {"subscribeButtonRenderer": {"channelId": "UCowner", "subscribed": true}}
              }}}}
            ]}}]}}}}}
            """)

        #expect(InnerTubeAPI().parseIsSubscribed(from: response, channelId: "UCowner") == true)
        #expect(InnerTubeAPI().parseIsSubscribed(from: response, channelId: "UCother") == false)
    }

    @Test("falls back to videoOwnerRenderer.subscriptionButton")
    func ownerSubscriptionButton() async throws {
        let response = try json(
            """
            {"videoOwnerRenderer": {
              "navigationEndpoint": {"browseEndpoint": {"browseId": "UCowner"}},
              "subscriptionButton": {"subscribed": true}}}
            """)

        #expect(InnerTubeAPI().parseIsSubscribed(from: response, channelId: "UCowner") == true)
    }

    @Test("nil when the response has no button for the channel (signed out)")
    func missing() async throws {
        let response = try json(#"{"contents": {"twoColumnWatchNextResults": {}}}"#)

        #expect(InnerTubeAPI().parseIsSubscribed(from: response, channelId: "UCowner") == nil)
    }
}
