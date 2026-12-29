import Foundation
import Testing

@testable import SmartTubeIOS
@testable import SmartTubeIOSCore

// MARK: - CommentsControllerTests (QA-012)
//
// A failed first page must surface as `loadFailed` (the sheet shows Try again), not as
// an empty list that reads "No comments yet".

private final class CommentsStubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var statusCode = 500
    nonisolated(unsafe) static var requests = 0
    nonisolated(unsafe) static var body = Data("{}".utf8)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests += 1
        let response = HTTPURLResponse(
            url: request.url!, statusCode: Self.statusCode, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("CommentsController", .serialized)
@MainActor
struct CommentsControllerTests {

    private func makeController() -> CommentsController {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CommentsStubProtocol.self]
        return CommentsController(api: InnerTubeAPI(authToken: nil, session: URLSession(configuration: config)))
    }

    private func waitUntilLoaded(_ controller: CommentsController) async {
        let deadline = Date().addingTimeInterval(30)
        while controller.isLoading, Date() < deadline { await Task.yield() }
    }

    @Test("A failed first page sets loadFailed; retry loads again and clears it")
    func failedLoadThenRetry() async {
        CommentsStubProtocol.body = Data("{}".utf8)
        CommentsStubProtocol.statusCode = 500
        CommentsStubProtocol.requests = 0
        let controller = makeController()

        controller.load(videoId: "dQw4w9WgXcQ")
        await waitUntilLoaded(controller)
        #expect(controller.loadFailed)
        #expect(!controller.isLoading)
        #expect(controller.comments.isEmpty)

        CommentsStubProtocol.statusCode = 200
        let before = CommentsStubProtocol.requests
        controller.retry()
        #expect(!controller.loadFailed)
        await waitUntilLoaded(controller)
        #expect(!controller.loadFailed)
        #expect(CommentsStubProtocol.requests > before)
    }

    @Test("retry() after a successful load is a no-op")
    func retryAfterSuccessIsNoOp() async {
        CommentsStubProtocol.body = Data("{}".utf8)
        CommentsStubProtocol.statusCode = 200
        CommentsStubProtocol.requests = 0
        let controller = makeController()

        controller.load(videoId: "dQw4w9WgXcQ")
        await waitUntilLoaded(controller)
        let after = CommentsStubProtocol.requests
        controller.retry()
        #expect(!controller.isLoading)
        #expect(CommentsStubProtocol.requests == after)
    }

    /// Answers both the first `/next` (engagement panel token) and every continuation
    /// (one thread plus a next-page token), so the list always has more to load.
    private static let pagedBody = Data(
        #"""
        {"engagementPanels": [{"engagementPanelSectionListRenderer": {"panelIdentifier": "comment-item-section",
          "content": {"continuationItemRenderer": {"continuationEndpoint": {"continuationCommand": {"token": "p1"}}}}}}],
         "onResponseReceivedEndpoints": [{"appendContinuationItemsAction": {"continuationItems": [
           {"commentThreadRenderer": {"commentViewModel": {"commentViewModel": {"commentId": "a"}}}},
           {"continuationItemRenderer": {"continuationEndpoint": {"continuationCommand": {"token": "p2"}}}}]}}],
         "frameworkUpdates": {"entityBatchUpdate": {"mutations": [{"payload": {"commentEntityPayload": {
           "properties": {"commentId": "a", "content": {"content": "Hi"}}, "author": {"displayName": "@a"}}}}]}}}
        """#.utf8)

    @Test("A failed later page sets loadMoreFailed instead of spinning; loadMore retries and clears it (QA-018)")
    func failedLoadMoreThenRetry() async {
        CommentsStubProtocol.body = Self.pagedBody
        CommentsStubProtocol.statusCode = 200
        let controller = makeController()
        controller.load(videoId: "dQw4w9WgXcQ")
        await waitUntilLoaded(controller)
        #expect(controller.comments.count == 1)
        #expect(controller.hasMore)

        CommentsStubProtocol.statusCode = 500
        controller.loadMore()
        await waitUntilLoaded(controller)
        #expect(controller.loadMoreFailed)
        #expect(!controller.loadFailed)
        #expect(controller.comments.count == 1)

        CommentsStubProtocol.statusCode = 200
        controller.loadMore()
        #expect(!controller.loadMoreFailed)
        await waitUntilLoaded(controller)
        #expect(!controller.loadMoreFailed)
        #expect(controller.comments.count == 2)
    }
}
