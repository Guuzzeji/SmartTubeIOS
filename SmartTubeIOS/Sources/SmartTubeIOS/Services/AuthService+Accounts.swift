import Foundation
import SmartTubeIOSCore
import WebKit

extension AuthService {

    // MARK: - Multiple Google accounts

    /// Makes another stored account active: swaps tokens, restores its Brand Account
    /// and drops caches bound to the previous account. Feeds reload on `.activeChannelDidChange`.
    public func switchAccount(id: String) async {
        guard id != activeAccountID, accounts.contains(where: { $0.id == id }) else { return }
        authLog.notice("switchAccount()")
        cancelSignIn()
        await prepareForAccountChange()
        guard let snap = await tokenManager.switchAccount(id: id) else { return }
        apply(snap, keepSAPISID: false)
        NotificationCenter.default.post(name: .activeChannelDidChange, object: nil)
    }

    /// Removes one account. Signing out of the active one switches to the next stored
    /// account, or leaves the app signed out when none is left.
    public func signOut(id: String) async {
        let wasActive = id == activeAccountID
        if wasActive {
            clearSession()
            await prepareForAccountChange()
        }
        let snap = await tokenManager.removeAccount(id: id)
        guard wasActive else {
            accounts = snap.accounts
            return
        }
        apply(snap, keepSAPISID: false)
        if snap.activeAccountID != nil {
            NotificationCenter.default.post(name: .activeChannelDidChange, object: nil)
        }
    }

    /// Called by the device-code flow once tokens arrive: stores the new account
    /// (keeping the others) and makes it active before its tokens are saved.
    func activateSignedInAccount(idToken: String?) async {
        let googleID = Self.accountID(fromIDToken: idToken)
        let id = googleID ?? UUID().uuidString
        if let current = activeAccountID, current != id { await prepareForAccountChange() }
        let snap = await tokenManager.addAccount(id: id)
        accounts = snap.accounts
        activeAccountID = snap.activeAccountID
        if let googleID { gaiaId = googleID }
    }

    /// Clears in-memory account state and the caches bound to the signed-in account.
    func prepareForAccountChange() async {
        resetAccountState()
        WatchLaterMembershipStore.shared.removeAll()
        AccountSubscriptionStore.shared.removeAll()
        await VideoPreloadCache.shared.evictAuthSensitiveData()
        // The cookie jar (SAPISID, YouTube session) belongs to one account at a time.
        await clearWebCookies()
    }

    /// Wipes both cookie stores (URLSession's and WKWebView's).
    func clearWebCookies() async {
        for cookie in HTTPCookieStorage.shared.cookies ?? [] {
            HTTPCookieStorage.shared.deleteCookie(cookie)
        }
        await WKWebsiteDataStore.default().removeData(
            ofTypes: [WKWebsiteDataTypeCookies], modifiedSince: Date(timeIntervalSince1970: 0))
    }

    /// Google account ID (`sub`) from the OIDC id_token the `openid` scope returns.
    nonisolated static func accountID(fromIDToken token: String?) -> String? {
        guard let payload = token?.split(separator: ".").dropFirst().first else { return nil }
        var base64 = payload.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let data = Data(base64Encoded: base64),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return json["sub"] as? String
    }
}
