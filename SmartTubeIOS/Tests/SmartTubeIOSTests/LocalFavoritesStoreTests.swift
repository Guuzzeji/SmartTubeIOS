import Foundation
import Testing

@testable import SmartTubeIOSCore

// MARK: - LocalFavoritesStoreTests

@MainActor
@Suite("LocalFavoritesStore")
struct LocalFavoritesStoreTests {

    private func makeStore() -> (LocalFavoritesStore, UserDefaults, String) {
        let suite = "LocalFavoritesStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (LocalFavoritesStore(defaults: defaults), defaults, suite)
    }

    private func video(_ id: String) -> Video {
        Video(id: id, title: "Title \(id)", channelTitle: "Chan", channelId: "UC1", viewCount: 42)
    }

    @Test("add puts the newest favorite first and contains reflects it")
    func addNewestFirst() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.add(video("a"))
        store.add(video("b"))
        #expect(store.videos.map(\.id) == ["b", "a"])
        #expect(store.contains("a"))
        #expect(!store.contains("c"))
    }

    @Test("adding the same video twice keeps one copy in place")
    func addIsIdempotent() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.add(video("a"))
        store.add(video("b"))
        store.add(video("a"))
        #expect(store.videos.map(\.id) == ["b", "a"])
    }

    @Test("remove and toggle")
    func removeAndToggle() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.toggle(video("a"))
        #expect(store.contains("a"))
        store.toggle(video("a"))
        #expect(!store.contains("a"))
        store.add(video("b"))
        store.remove("b")
        #expect(store.videos.isEmpty)
    }

    @Test("persists across instances sharing the same defaults, keeping display fields")
    func persists() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        var favorite = video("a")
        favorite.notInterestedToken = "token"
        store.add(favorite)
        let reloaded = LocalFavoritesStore(defaults: defaults)
        #expect(reloaded.videos.map(\.id) == ["a"])
        #expect(reloaded.videos.first?.viewCount == 42)
        #expect(reloaded.videos.first?.notInterestedToken == nil, "per-fetch tokens are not persisted")
    }
}
