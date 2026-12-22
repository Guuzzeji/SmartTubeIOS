import Foundation
import Synchronization
import os

private let configLog = Logger(subsystem: appSubsystem, category: "ClientConfig")

// MARK: - StreamSourceID

/// Stable ids for `StreamSource`s. Used as `ClientConfig.sourceOrder` entries, `clients`
/// keys and `StreamSourceStats` keys.
public enum StreamSourceID: String, CaseIterable, Sendable {
    case visionOS = "visionos"
    case mweb
    case webSafari = "websafari"
    case tvEmbedded = "tvembedded"
    case webViewHLS = "webview-hls"
}

// MARK: - ClientConfig

/// Remotely updatable InnerTube client identities and stream-source order (Phase 3b).
/// When YouTube breaks a client, edit `config/client-config.json` instead of shipping a build.
public struct ClientConfig: Codable, Sendable, Equatable {
    public struct Client: Codable, Sendable, Equatable {
        public var version: String
        public var userAgent: String?
    }

    /// The only schema this build understands. A remote file with another value is ignored.
    public static let currentSchemaVersion = 1
    /// Where `ClientConfigStore` fetches the config from.
    public static let remoteURL = URL(
        string: "https://raw.githubusercontent.com/Guuzzeji/SmartTubeIOS/iphone-fork/config/client-config.json")!

    public var schemaVersion: Int
    /// Free-form label bumped on every edit; shown in Settings › Playback diagnostics.
    public var configVersion: String
    /// Overrides keyed by `StreamSourceID` raw value.
    public var clients: [String: Client]
    /// `StreamSourceID` raw values in the order the pipeline tries them.
    public var sourceOrder: [String]
    /// Kill switches: ids listed here are never tried.
    public var disabledSources: [String]
    public var budgetSeconds: Double

    /// Mirrors the `InnerTubeClients` constants. Keep `config/client-config.json` equal to this.
    public static let bundled = ClientConfig(
        schemaVersion: currentSchemaVersion,
        configVersion: "2026-12-22.1",
        clients: [
            StreamSourceID.visionOS.rawValue: Client(
                version: InnerTubeClients.VisionOS.defaultVersion,
                userAgent: InnerTubeClients.VisionOS.defaultUserAgent),
            StreamSourceID.mweb.rawValue: Client(
                version: InnerTubeClients.MWEB.defaultVersion, userAgent: InnerTubeClients.MWEB.defaultUserAgent),
            StreamSourceID.webSafari.rawValue: Client(
                version: InnerTubeClients.WebSafari.defaultVersion,
                userAgent: InnerTubeClients.WebSafari.defaultUserAgent),
            StreamSourceID.tvEmbedded.rawValue: Client(
                version: InnerTubeClients.TVEmbedded.defaultVersion, userAgent: nil),
        ],
        sourceOrder: StreamSourceID.allCases.map(\.rawValue),
        disabledSources: [],
        budgetSeconds: Double(PlaybackTuning.streamResolutionBudget.components.seconds)
    )

    /// Rejects configs this build can't use safely.
    public var isValid: Bool {
        schemaVersion == Self.currentSchemaVersion && !sourceOrder.isEmpty && budgetSeconds > 0
            && clients.values.allSatisfy { !$0.version.isEmpty && $0.userAgent?.isEmpty != true }
    }

    /// Decodes and validates `data`; nil when missing, malformed or invalid.
    public static func decode(_ data: Data?) -> ClientConfig? {
        guard let data, let config = try? JSONDecoder().decode(ClientConfig.self, from: data), config.isValid
        else { return nil }
        return config
    }

    /// `decode(data)`, or `bundled` on any problem.
    public static func resolved(from data: Data?) -> ClientConfig { decode(data) ?? .bundled }

    public var budget: Duration { .milliseconds(Int(budgetSeconds * 1000)) }

    func client(_ id: StreamSourceID) -> Client? { clients[id.rawValue] }

    /// Enabled source ids in config order, with `lastWinner` moved first when it is enabled.
    public func orderedSourceIDs(lastWinner: String?) -> [String] {
        var ids = sourceOrder.filter { !disabledSources.contains($0) }
        if let lastWinner, let index = ids.firstIndex(of: lastWinner) {
            ids.insert(ids.remove(at: index), at: 0)
        }
        return ids
    }

    // MARK: Active config

    private static let activeStorage = Mutex(ClientConfig.bundled)

    /// The config in effect. Read synchronously by `InnerTubeClients`; written by `ClientConfigStore`.
    public static var active: ClientConfig { activeStorage.withLock { $0 } }

    static func activate(_ config: ClientConfig) { activeStorage.withLock { $0 = config } }
}

// MARK: - ClientConfigStore

/// Fetches the remote `ClientConfig`, caches the last good copy and activates it.
/// Any failure leaves the cached (or bundled) config in effect.
public actor ClientConfigStore {
    public static let shared = ClientConfigStore()

    static let cacheKey = "clientConfig.lastGoodJSON"
    static let fetchedAtKey = "clientConfig.fetchedAt"

    private let defaults: UserDefaults
    private let fetch: @Sendable (URL) async throws -> Data

    public init(
        defaults: UserDefaults = .standard,
        fetch: @escaping @Sendable (URL) async throws -> Data = { try await URLSession.shared.data(from: $0).0 }
    ) {
        self.defaults = defaults
        self.fetch = fetch
    }

    /// Activates the cached config, then refetches when the cache is missing, older than
    /// `PlaybackTuning.clientConfigRefreshInterval`, or `force` is set. Returns the active config.
    @discardableResult
    public func refresh(force: Bool = false) async -> ClientConfig {
        let cached = ClientConfig.decode(defaults.data(forKey: Self.cacheKey))
        ClientConfig.activate(cached ?? .bundled)
        let fetchedAt = defaults.object(forKey: Self.fetchedAtKey) as? Date ?? .distantPast
        let age = Duration.seconds(Date().timeIntervalSince(fetchedAt))
        guard force || cached == nil || age >= PlaybackTuning.clientConfigRefreshInterval else {
            return ClientConfig.active
        }
        do {
            let data = try await fetch(ClientConfig.remoteURL)
            guard let config = ClientConfig.decode(data) else {
                configLog.error(
                    "[config] remote config invalid — keeping \(ClientConfig.active.configVersion, privacy: .public)")
                return ClientConfig.active
            }
            defaults.set(data, forKey: Self.cacheKey)
            defaults.set(Date(), forKey: Self.fetchedAtKey)
            ClientConfig.activate(config)
            configLog.notice("[config] activated remote config \(config.configVersion, privacy: .public)")
        } catch {
            configLog.error(
                "[config] fetch failed: \(error) — keeping \(ClientConfig.active.configVersion, privacy: .public)")
        }
        return ClientConfig.active
    }
}
