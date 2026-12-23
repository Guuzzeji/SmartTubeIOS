import Foundation
import Testing

@testable import SmartTubeIOSCore

/// Trimmed from real WEB `/next` comments and replies continuation responses (2026-12).
@Suite("Comments parsing")
struct CommentsParsingTests {
    private func json(_ string: String) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(string.utf8)) as? [String: Any])
    }

    private func entity(_ id: String, _ text: String, replyCount: String = "") -> String {
        """
        {"payload": {"commentEntityPayload": {
          "properties": {"commentId": "\(id)", "content": {"content": "\(text)"},
                         "publishedTime": "7 years ago", "toolbarStateKey": "state-\(id)"},
          "author": {"displayName": "@\(id)", "avatarThumbnailUrl": "https://yt3.ggpht.com/\(id)"},
          "toolbar": {"likeCountNotliked": "112K", "likeCountLiked": "112K", "replyCount": "\(replyCount)"}
        }}}
        """
    }

    @Test("orders threads by the item list and reads reply and next-page tokens")
    func topLevelPage() async throws {
        let response = try json(
            """
            {"onResponseReceivedEndpoints": [
              {"reloadContinuationItemsCommand": {"continuationItems": [{"commentsHeaderRenderer": {}}]}},
              {"reloadContinuationItemsCommand": {"continuationItems": [
                {"commentThreadRenderer": {
                  "commentViewModel": {"commentViewModel": {"commentId": "a"}},
                  "replies": {"commentRepliesRenderer": {"contents": [{"continuationItemRenderer": {
                    "continuationEndpoint": {"continuationCommand": {"token": "replies-a"}}}}]}}}},
                {"commentThreadRenderer": {"commentViewModel": {"commentViewModel": {"commentId": "b"}}}},
                {"continuationItemRenderer": {
                  "continuationEndpoint": {"continuationCommand": {"token": "page-2"}}}}
              ]}}
            ],
            "frameworkUpdates": {"entityBatchUpdate": {"mutations": [
              \(entity("b", "Second")),
              \(entity("a", "First", replyCount: "793")),
              {"payload": {"engagementToolbarStateEntityPayload": {
                "key": "state-b", "likeState": "TOOLBAR_LIKE_STATE_LIKED"}}}
            ]}}}
            """)

        let page = await InnerTubeAPI().parseComments(from: response)

        #expect(page.comments.map(\.id) == ["a", "b"])
        #expect(page.comments.map(\.text) == ["First", "Second"])
        #expect(page.comments[0].replyCount == "793")
        #expect(page.comments[0].repliesToken == "replies-a")
        #expect(page.comments[0].likeCount == "112K")
        #expect(page.comments[1].repliesToken == nil)
        #expect(page.comments[1].isLiked)
        #expect(page.nextToken == "page-2")
    }

    @Test("reads replies and the Show more replies token")
    func repliesPage() async throws {
        let response = try json(
            """
            {"onResponseReceivedEndpoints": [
              {"appendContinuationItemsAction": {"continuationItems": [
                {"commentViewModel": {"commentId": "a.1"}},
                {"commentViewModel": {"commentId": "a.2"}},
                {"continuationItemRenderer": {"button": {"buttonRenderer": {
                  "command": {"continuationCommand": {"token": "replies-a-2"}}}}}}
              ]}}
            ],
            "frameworkUpdates": {"entityBatchUpdate": {"mutations": [
              \(entity("a.1", "Reply one")), \(entity("a.2", "Reply two"))
            ]}}}
            """)

        let page = await InnerTubeAPI().parseComments(from: response)

        #expect(page.comments.map(\.id) == ["a.1", "a.2"])
        #expect(page.nextToken == "replies-a-2")
    }
}
