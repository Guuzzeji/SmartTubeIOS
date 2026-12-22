import Foundation
import Testing

@testable import SmartTubeIOSCore

@Suite("ClientConfig")
struct ClientConfigTests {
    private static func json(_ config: ClientConfig) throws -> Data { try JSONEncoder().encode(config) }

    @Test("the bundled default is valid and mirrors InnerTubeClients")
    func bundledDefault() {
        let bundled = ClientConfig.bundled
        #expect(bundled.isValid)
        #expect(bundled.sourceOrder == StreamSourceID.allCases.map(\.rawValue))
        #expect(bundled.client(.visionOS)?.version == InnerTubeClients.VisionOS.defaultVersion)
        #expect(bundled.client(.webSafari)?.userAgent == InnerTubeClients.WebSafari.defaultUserAgent)
    }

    @Test("decodes a valid config")
    func decodesValid() throws {
        var config = ClientConfig.bundled
        config.configVersion = "remote-1"
        config.disabledSources = ["mweb"]
        config.clients["visionos"] = .init(version: "9.99", userAgent: "UA")
        #expect(ClientConfig.resolved(from: try Self.json(config)) == config)
    }

    @Test("missing or malformed JSON falls back to the bundled default")
    func invalidFallsBack() {
        #expect(ClientConfig.resolved(from: nil) == .bundled)
        #expect(ClientConfig.resolved(from: Data("not json".utf8)) == .bundled)
        #expect(ClientConfig.resolved(from: Data(#"{"schemaVersion": 1}"#.utf8)) == .bundled)
    }

    @Test("validation rejects a wrong schemaVersion, an empty order and empty versions")
    func validation() throws {
        var wrongSchema = ClientConfig.bundled
        wrongSchema.schemaVersion = ClientConfig.currentSchemaVersion + 1
        var emptyOrder = ClientConfig.bundled
        emptyOrder.sourceOrder = []
        var emptyVersion = ClientConfig.bundled
        emptyVersion.clients["mweb"] = .init(version: "", userAgent: nil)
        for config in [wrongSchema, emptyOrder, emptyVersion] {
            #expect(!config.isValid)
            #expect(ClientConfig.resolved(from: try Self.json(config)) == .bundled)
        }
    }

    private actor FetchCounter {
        var count = 0
        func increment() { count += 1 }
    }

    @Test("store caches the last good config, throttles refetches and survives fetch errors")
    func storeCachesAndThrottles() async throws {
        defer { ClientConfig.activate(.bundled) }
        let suite = "ClientConfigTests.\(UUID())"
        var remote = ClientConfig.bundled
        remote.configVersion = "remote-test"
        let data = try Self.json(remote)
        let counter = FetchCounter()
        let store = ClientConfigStore(defaults: UserDefaults(suiteName: suite)!) { _ in
            await counter.increment()
            return data
        }
        #expect(await store.refresh() == remote)
        #expect(await store.refresh() == remote)
        #expect(await counter.count == 1)

        struct Offline: Error {}
        let failing = ClientConfigStore(defaults: UserDefaults(suiteName: suite)!) { _ in throw Offline() }
        #expect(await failing.refresh(force: true) == remote)
        let fresh = ClientConfigStore(defaults: UserDefaults(suiteName: "ClientConfigTests.\(UUID())")!) { _ in
            throw Offline()
        }
        #expect(await fresh.refresh() == .bundled)
    }
}

@Suite("StreamSourceStats")
struct StreamSourceStatsTests {
    private static func defaults(_ suite: String = "StreamSourceStatsTests.\(UUID())") -> UserDefaults {
        UserDefaults(suiteName: suite)!
    }

    @Test("keeps only the last capacity events and persists them")
    func ringBufferCaps() async {
        let suite = "StreamSourceStatsTests.\(UUID())"
        let stats = StreamSourceStats(defaults: Self.defaults(suite))
        for index in 0..<(StreamSourceStats.capacity + 10) {
            await stats.record(source: "s\(index)", success: true, seconds: 1)
        }
        let events = await stats.allEvents
        #expect(events.count == StreamSourceStats.capacity)
        #expect(events.first?.source == "s10")
        #expect(await StreamSourceStats(defaults: Self.defaults(suite)).allEvents == events)
    }

    @Test("lastWinner is the most recent success and summaries compute the rate")
    func winnerAndSummaries() async {
        let stats = StreamSourceStats(defaults: Self.defaults())
        await stats.record(source: "a", success: true, seconds: 1)
        await stats.record(source: "b", success: true, seconds: 2)
        await stats.record(source: "a", success: false, seconds: 3)
        #expect(await stats.lastWinner == "b")
        let a = await stats.summaries().first { $0.id == "a" }
        #expect(a == .init(id: "a", attempts: 2, successRate: 0.5, averageSeconds: 2))
    }
}
