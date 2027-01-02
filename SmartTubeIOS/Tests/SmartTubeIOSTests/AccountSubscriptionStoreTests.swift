import Foundation
import Testing

@testable import SmartTubeIOSCore

@Suite("Account Subscription Store")
@MainActor
struct AccountSubscriptionStoreTests {

    nonisolated private static func channel(_ id: String) -> Channel { Channel(id: id, title: id) }

    @Test("Loads once, then tracks subscribe and unsubscribe")
    func loadAndMark() async {
        let store = AccountSubscriptionStore()
        await store.loadIfNeeded { [Self.channel("UCa")] }
        #expect(store.contains("UCa"))
        await store.loadIfNeeded {
            Issue.record("fetched twice")
            return []
        }
        store.mark("UCb", subscribed: true)
        store.mark("UCa", subscribed: false)
        #expect(store.channelIds == ["UCb"])
    }

    @Test("A failed load stays unloaded so the next call retries")
    func failedLoadRetries() async {
        struct Failure: Error {}
        let store = AccountSubscriptionStore()
        await store.loadIfNeeded { throw Failure() }
        #expect(store.channelIds == nil)
        await store.loadIfNeeded { [Self.channel("UCa")] }
        #expect(store.contains("UCa"))
    }

    @Test("A channel's own button state wins over the feed-derived list, and counts before it loads")
    func channelStateWins() async {
        let store = AccountSubscriptionStore()
        #expect(!store.isKnown("UCa"))
        store.mark("UCa", subscribed: true)
        #expect(store.isKnown("UCa"))
        #expect(store.contains("UCa"))
        await store.loadIfNeeded { [] }
        #expect(store.contains("UCa"))
        store.mark("UCa", subscribed: false)
        #expect(!store.contains("UCa"))
    }

    @Test("Matches a list entry stored by @handle")
    func handleMatch() async {
        let store = AccountSubscriptionStore()
        await store.loadIfNeeded { [Self.channel("@chan")] }
        #expect(store.contains("UCa", handle: "@chan"))
        #expect(!store.contains("UCa"))
    }

    @Test("removeAll forgets the account's channels")
    func removeAll() async {
        let store = AccountSubscriptionStore()
        await store.loadIfNeeded { [Self.channel("UCa")] }
        store.mark("UCb", subscribed: true)
        store.removeAll()
        #expect(store.channelIds == nil)
        #expect(!store.isKnown("UCb"))
        #expect(!store.contains("UCa"))
    }
}
