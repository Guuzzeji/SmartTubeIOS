import Foundation
import Testing

@testable import SmartTubeIOS
@testable import SmartTubeIOSCore

// MARK: - Multiple Google accounts (TokenManager)

/// In-memory keychain fake at the `KeychainStore` seam.
private final class InMemoryKeychain: KeychainStore, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: String]

    init(_ items: [String: String] = [:]) { self.items = items }

    func string(forKey key: String) -> String? { lock.withLock { items[key] } }
    func set(_ value: String?, forKey key: String) { lock.withLock { items[key] = value } }
}

@Suite("TokenManager — multiple accounts")
struct MultiAccountTokenManagerTests {

    private func signIn(_ tm: TokenManager, id: String, token: String, name: String) async {
        _ = await tm.addAccount(id: id)
        await tm.setToken(
            access: token, refresh: "refresh-\(token)", expiry: Date(timeIntervalSinceNow: 3600),
            accountName: name, avatarURL: nil)
    }

    @Test("migrates the legacy single-account keys into one stored account")
    func migratesLegacyKeys() {
        let keychain = InMemoryKeychain([
            "st_access_token": "legacy-access",
            "st_refresh_token": "legacy-refresh",
            "st_account_name": "Alice",
            "st_page_id": "111",
            "st_sapisid": "legacy-sapisid",
        ])

        let snap = TokenManager(keychain: keychain).initialSnapshot

        #expect(snap.accounts.count == 1)
        #expect(snap.activeAccountID == snap.accounts.first?.id)
        #expect(snap.accessToken == "legacy-access")
        #expect(snap.refreshToken == "legacy-refresh")
        #expect(snap.sapisid == "legacy-sapisid")
        #expect(snap.accountName == "Alice")
        #expect(snap.pageId == "111")
        for key in ["st_access_token", "st_refresh_token", "st_account_name", "st_page_id", "st_sapisid"] {
            #expect(keychain.string(forKey: key) == nil)
        }
        // A second launch reads the migrated account, not a new one.
        let again = TokenManager(keychain: keychain).initialSnapshot
        #expect(again.accounts == snap.accounts)
        #expect(again.accessToken == "legacy-access")
    }

    @Test("adding a second account keeps the first")
    func addKeepsFirst() async {
        let tm = TokenManager(keychain: InMemoryKeychain())
        await signIn(tm, id: "a", token: "token-a", name: "Alice")
        await signIn(tm, id: "b", token: "token-b", name: "Bob")

        #expect(await tm.currentAccounts().map(\.id) == ["a", "b"])
        #expect(await tm.currentAccounts().map(\.name) == ["Alice", "Bob"])
        #expect(await tm.currentAccountID() == "b")
    }

    @Test("switching accounts changes the active access token and Brand Account")
    func switchChangesToken() async {
        let keychain = InMemoryKeychain()
        let tm = TokenManager(keychain: keychain)
        await signIn(tm, id: "a", token: "token-a", name: "Alice")
        await tm.setPageId("brand-a")
        await signIn(tm, id: "b", token: "token-b", name: "Bob")
        #expect(await tm.currentAccessToken() == "token-b")
        #expect(await tm.currentPageId() == nil)

        let snap = await tm.switchAccount(id: "a")

        #expect(await tm.currentAccessToken() == "token-a")
        #expect(snap?.pageId == "brand-a")
        #expect(TokenManager(keychain: keychain).initialSnapshot.accessToken == "token-a")
        #expect(await tm.switchAccount(id: "missing") == nil)
    }

    @Test("signing out of the active account switches to the remaining one")
    func removeActiveSwitches() async {
        let tm = TokenManager(keychain: InMemoryKeychain())
        await signIn(tm, id: "a", token: "token-a", name: "Alice")
        await signIn(tm, id: "b", token: "token-b", name: "Bob")

        let snap = await tm.removeAccount(id: "b")

        #expect(snap.activeAccountID == "a")
        #expect(snap.accessToken == "token-a")
        #expect(snap.accounts.map(\.id) == ["a"])
        #expect(await tm.currentAccessToken() == "token-a")
    }

    @Test("signing out of the last account leaves the app signed out")
    func removeLastSignsOut() async {
        let keychain = InMemoryKeychain()
        let tm = TokenManager(keychain: keychain)
        await signIn(tm, id: "a", token: "token-a", name: "Alice")

        let snap = await tm.removeAccount(id: "a")

        #expect(snap.activeAccountID == nil)
        #expect(snap.accounts.isEmpty)
        #expect(await tm.isSignedIn() == false)
        let relaunch = TokenManager(keychain: keychain).initialSnapshot
        #expect(relaunch.accessToken == nil)
        #expect(relaunch.accounts.isEmpty)
    }

    @Test("reads the Google account ID from the id_token sub claim")
    func accountIDFromIDToken() throws {
        let payload = try JSONSerialization.data(withJSONObject: ["sub": "1234567890"])
            .base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
        #expect(AuthService.accountID(fromIDToken: "header.\(payload).signature") == "1234567890")
        #expect(AuthService.accountID(fromIDToken: nil) == nil)
        #expect(AuthService.accountID(fromIDToken: "garbage") == nil)
    }
}
