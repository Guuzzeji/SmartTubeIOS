import Foundation
import os

private let keychainLog = Logger(subsystem: appSubsystem, category: "Keychain")

// MARK: - StoredAccount

/// One signed-in Google account. Secrets (tokens, SAPISID) live in separate
/// keychain items keyed `<key>.<id>`; this index holds only display data.
public struct StoredAccount: Codable, Sendable, Identifiable, Equatable {
    /// Google account ID (OIDC `sub`) when known, otherwise a UUID assigned at sign-in.
    public let id: String
    public var name: String?
    public var avatarURL: URL?
    /// Selected Brand Account of this account (nil = primary).
    public var lastPageId: String?
    /// Google account email (accounts_list `accountByline`).
    public var email: String?

    public init(
        id: String, name: String? = nil, avatarURL: URL? = nil, lastPageId: String? = nil, email: String? = nil
    ) {
        self.id = id
        self.name = name
        self.avatarURL = avatarURL
        self.lastPageId = lastPageId
        self.email = email
    }
}

// MARK: - KeychainStore

/// String key/value seam over the keychain so tests can use an in-memory fake.
public protocol KeychainStore: Sendable {
    func string(forKey key: String) -> String?
    /// nil deletes the item.
    func set(_ value: String?, forKey key: String)
}

public struct SystemKeychain: KeychainStore {
    let service: String

    public init(service: String) { self.service = service }

    public func string(forKey key: String) -> String? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
            let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func set(_ value: String?, forKey key: String) {
        let deleteQuery: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key,
        ]
        guard let value, let data = value.data(using: .utf8) else {
            let status = SecItemDelete(deleteQuery as CFDictionary)
            if status != errSecSuccess && status != errSecItemNotFound { logFailure("SecItemDelete", status, key) }
            return
        }
        let addQuery: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key,
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock,
        ]
        var status = SecItemAdd(addQuery as CFDictionary, nil)
        if status == errSecDuplicateItem {
            status = SecItemUpdate(deleteQuery as CFDictionary, [kSecValueData: data] as CFDictionary)
        }
        if status != errSecSuccess { logFailure("SecItemAdd/Update", status, key) }
    }

    /// -34018 (errSecMissingEntitlement) means the build has no application-identifier
    /// entitlement (e.g. CODE_SIGNING_ALLOWED=NO); the session then lives in memory only.
    private func logFailure(_ op: String, _ status: OSStatus, _ key: String) {
        let message = SecCopyErrorMessageString(status, nil) as String? ?? "unknown"
        keychainLog.error(
            "\(op, privacy: .public) failed for \(String(key.prefix { $0 != "." }), privacy: .public): OSStatus \(status, privacy: .public) (\(message, privacy: .public))"
        )
    }
}

// MARK: - TokenManager
//
// Actor that owns all Keychain storage for OAuth tokens of every signed-in account.
//
// AuthService creates and holds a TokenManager, reading initial token state
// via `initialSnapshot` (nonisolated — safe from synchronous init).
// Consumers that want to react to future token changes subscribe to `updates`.
// The `current*` reads and the setters always act on the active account.

public actor TokenManager {

    // MARK: - Types

    public enum Update: Sendable {
        case refreshed(token: String?, expiresAt: Date?)
        case signedOut
    }

    public struct Snapshot: Sendable {
        public let accessToken: String?
        public let refreshToken: String?
        public let tokenExpiry: Date?
        public let accountName: String?
        public let accountAvatarURL: URL?
        public let accountEmail: String?
        /// YouTube.com SAPISID cookie for WEB_CREATOR SAPISIDHASH auth.
        public let sapisid: String?
        /// Selected Brand Account (nil = primary account).
        public let pageId: String?
        public let accounts: [StoredAccount]
        public let activeAccountID: String?
    }

    private struct Secrets {
        var access: String?
        var refresh: String?
        var expiry: Date?
        var sapisid: String?
    }

    // MARK: - Keys

    private static let indexKey = "st_accounts"
    private static let activeKey = "st_active_account"
    private static let accessKey = "st_access_token"
    private static let refreshKey = "st_refresh_token"
    private static let expiryKey = "st_token_expiry"
    private static let sapisidKey = "st_sapisid"
    private static let secretKeys = [accessKey, refreshKey, expiryKey, sapisidKey]
    /// Pre-multi-account items, migrated once into the first StoredAccount.
    private static let legacyKeys = secretKeys + ["st_account_name", "st_avatar_url", "st_page_id"]

    // MARK: - State

    private let keychain: any KeychainStore
    private var accounts: [StoredAccount]
    private var activeID: String?
    private var secrets: Secrets

    // MARK: - Stream

    private var continuation: AsyncStream<Update>.Continuation?

    /// Subscribe to receive future token updates without polling AuthService.
    /// `nonisolated let` — accessible without `await`, safe cross-actor.
    public nonisolated let updates: AsyncStream<Update>

    // MARK: - Initial snapshot

    /// Snapshot of the active account's Keychain values at init time.
    /// `nonisolated let` — AuthService.init() reads this without `await`.
    public nonisolated let initialSnapshot: Snapshot

    // MARK: - Init

    public init(keychainService: String = "com.smarttube.auth") {
        self.init(keychain: SystemKeychain(service: keychainService))
    }

    public init(keychain: any KeychainStore) {
        self.keychain = keychain

        var cont: AsyncStream<Update>.Continuation!
        let stream = AsyncStream<Update> { cont = $0 }
        updates = stream
        continuation = cont

        Self.migrateLegacy(keychain)
        let accounts = Self.loadIndex(keychain)
        let stored = keychain.string(forKey: Self.activeKey)
        let activeID = accounts.contains { $0.id == stored } ? stored : accounts.first?.id
        let secrets = Self.loadSecrets(keychain, id: activeID)
        self.accounts = accounts
        self.activeID = activeID
        self.secrets = secrets
        initialSnapshot = Self.snapshot(accounts, activeID, secrets)
    }

    // MARK: - Reads

    public func currentAccessToken() -> String? { secrets.access }
    public func currentRefreshToken() -> String? { secrets.refresh }
    public func currentTokenExpiry() -> Date? { secrets.expiry }
    public func currentAccountName() -> String? { activeAccount?.name }
    public func currentAvatarURL() -> URL? { activeAccount?.avatarURL }
    public func currentPageId() -> String? { activeAccount?.lastPageId }
    public func isSignedIn() -> Bool { secrets.access != nil }
    public func currentAccounts() -> [StoredAccount] { accounts }
    public func currentAccountID() -> String? { activeID }

    // MARK: - Mutations (active account)

    public func setToken(
        access: String?,
        refresh: String?,
        expiry: Date?,
        accountName: String?,
        avatarURL: URL?,
        email: String? = nil
    ) {
        if activeID == nil { activate(UUID().uuidString) }
        secrets.access = access
        secrets.refresh = refresh
        secrets.expiry = expiry
        updateActive {
            $0.name = accountName
            $0.avatarURL = avatarURL
            $0.email = email
        }
        saveSecrets()
        continuation?.yield(.refreshed(token: access, expiresAt: expiry))
    }

    /// Persists the SAPISID cookie to Keychain so it survives app restarts and
    /// is available on the next launch without requiring a fresh cookie exchange.
    public func setSAPISID(_ value: String?) {
        secrets.sapisid = value
        saveSecrets()
    }

    public func setPageId(_ value: String?) {
        updateActive { $0.lastPageId = value }
    }

    // MARK: - Mutations (account list)

    /// Adds `id` (no-op if already stored) and makes it active.
    public func addAccount(id: String) -> Snapshot {
        activate(id)
        return snapshot()
    }

    /// Makes a stored account active; nil if `id` is unknown.
    public func switchAccount(id: String) -> Snapshot? {
        guard accounts.contains(where: { $0.id == id }) else { return nil }
        activate(id)
        continuation?.yield(.refreshed(token: secrets.access, expiresAt: secrets.expiry))
        return snapshot()
    }

    /// Removes one account. If it was active, the first remaining account becomes active.
    public func removeAccount(id: String) -> Snapshot {
        deleteSecrets(id: id)
        accounts.removeAll { $0.id == id }
        saveIndex()
        if id == activeID {
            activeID = nil
            secrets = Secrets()
            if let next = accounts.first?.id {
                activate(next)
                continuation?.yield(.refreshed(token: secrets.access, expiresAt: secrets.expiry))
            } else {
                keychain.set(nil, forKey: Self.activeKey)
                continuation?.yield(.signedOut)
            }
        }
        return snapshot()
    }

    /// Removes every account.
    public func clearToken() {
        for account in accounts { deleteSecrets(id: account.id) }
        accounts = []
        activeID = nil
        secrets = Secrets()
        keychain.set(nil, forKey: Self.indexKey)
        keychain.set(nil, forKey: Self.activeKey)
        continuation?.yield(.signedOut)
    }

    // MARK: - Private

    private var activeAccount: StoredAccount? {
        accounts.first { $0.id == activeID }
    }

    private func snapshot() -> Snapshot { Self.snapshot(accounts, activeID, secrets) }

    private func activate(_ id: String) {
        if !accounts.contains(where: { $0.id == id }) {
            accounts.append(StoredAccount(id: id))
            saveIndex()
        }
        activeID = id
        keychain.set(id, forKey: Self.activeKey)
        secrets = Self.loadSecrets(keychain, id: id)
    }

    private func updateActive(_ change: (inout StoredAccount) -> Void) {
        guard let index = accounts.firstIndex(where: { $0.id == activeID }) else { return }
        change(&accounts[index])
        saveIndex()
    }

    private func saveIndex() {
        let json = (try? JSONEncoder().encode(accounts)).flatMap { String(data: $0, encoding: .utf8) }
        keychain.set(accounts.isEmpty ? nil : json, forKey: Self.indexKey)
    }

    private func saveSecrets() {
        guard let id = activeID else { return }
        keychain.set(secrets.access, forKey: "\(Self.accessKey).\(id)")
        keychain.set(secrets.refresh, forKey: "\(Self.refreshKey).\(id)")
        keychain.set(
            secrets.expiry.map { ISO8601DateFormatter().string(from: $0) }, forKey: "\(Self.expiryKey).\(id)")
        keychain.set(secrets.sapisid, forKey: "\(Self.sapisidKey).\(id)")
    }

    private func deleteSecrets(id: String) {
        for key in Self.secretKeys { keychain.set(nil, forKey: "\(key).\(id)") }
    }

    // MARK: - Static helpers (nonisolated — safe to call from init)

    private static func snapshot(_ accounts: [StoredAccount], _ activeID: String?, _ s: Secrets) -> Snapshot {
        let active = accounts.first { $0.id == activeID }
        return Snapshot(
            accessToken: s.access,
            refreshToken: s.refresh,
            tokenExpiry: s.expiry,
            accountName: active?.name,
            accountAvatarURL: active?.avatarURL,
            accountEmail: active?.email,
            sapisid: s.sapisid,
            pageId: active?.lastPageId,
            accounts: accounts,
            activeAccountID: activeID
        )
    }

    private static func loadIndex(_ keychain: any KeychainStore) -> [StoredAccount] {
        guard let json = keychain.string(forKey: indexKey), let data = json.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([StoredAccount].self, from: data)) ?? []
    }

    private static func loadSecrets(_ keychain: any KeychainStore, id: String?) -> Secrets {
        guard let id else { return Secrets() }
        return Secrets(
            access: keychain.string(forKey: "\(accessKey).\(id)"),
            refresh: keychain.string(forKey: "\(refreshKey).\(id)"),
            expiry: keychain.string(forKey: "\(expiryKey).\(id)").flatMap { ISO8601DateFormatter().date(from: $0) },
            sapisid: keychain.string(forKey: "\(sapisidKey).\(id)")
        )
    }

    /// One-time move of the single-account fixed keys into a StoredAccount.
    /// The legacy account gets a UUID: its Google ID isn't stored anywhere.
    private static func migrateLegacy(_ keychain: any KeychainStore) {
        guard keychain.string(forKey: indexKey) == nil,
            keychain.string(forKey: accessKey) != nil || keychain.string(forKey: refreshKey) != nil
        else { return }
        let id = UUID().uuidString
        let account = StoredAccount(
            id: id,
            name: keychain.string(forKey: "st_account_name"),
            avatarURL: keychain.string(forKey: "st_avatar_url").flatMap(URL.init(string:)),
            lastPageId: keychain.string(forKey: "st_page_id")
        )
        for key in secretKeys { keychain.set(keychain.string(forKey: key), forKey: "\(key).\(id)") }
        let json = (try? JSONEncoder().encode([account])).flatMap { String(data: $0, encoding: .utf8) }
        keychain.set(json, forKey: indexKey)
        keychain.set(id, forKey: activeKey)
        for key in legacyKeys { keychain.set(nil, forKey: key) }
    }
}
