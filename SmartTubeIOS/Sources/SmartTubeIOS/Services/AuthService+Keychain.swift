import Foundation
import SmartTubeIOSCore

extension AuthService {

    // MARK: - Persistence (delegates to TokenManager)

    func saveToKeychain() {
        let access = accessToken
        let refresh = refreshToken
        let expiry = tokenExpiry
        let name = accountName
        let avatar = accountAvatarURL
        let email = accountEmail
        Task {
            await tokenManager.setToken(
                access: access,
                refresh: refresh,
                expiry: expiry,
                accountName: name,
                avatarURL: avatar,
                email: email
            )
            accounts = await tokenManager.currentAccounts()
            activeAccountID = await tokenManager.currentAccountID()
        }
    }

    /// Loads the active account of `snap` into the observable state.
    /// `keepSAPISID: false` after the cookie jar was wiped, so SAPISID is fetched again.
    func apply(_ snap: TokenManager.Snapshot, keepSAPISID: Bool = true) {
        accounts = snap.accounts
        activeAccountID = snap.activeAccountID
        accessToken = snap.accessToken
        refreshToken = snap.refreshToken
        tokenExpiry = snap.tokenExpiry
        accountName = snap.accountName
        accountAvatarURL = snap.accountAvatarURL
        accountEmail = snap.accountEmail
        sapisid = keepSAPISID ? snap.sapisid : nil
        activePageId = snap.pageId
        ActiveChannel.shared.set(pageId: snap.pageId)
        // If the stored access token has already expired, clear it so that
        // view observers (e.g. HomeView.task(id: auth.accessToken)) don't fire
        // API requests with a stale token. scheduleProactiveRefresh() will
        // obtain a fresh token and set accessToken once it succeeds.
        if let expiry = tokenExpiry, expiry <= Date() {
            accessToken = nil
        }
        isSignedIn = accessToken != nil || refreshToken != nil
        if isSignedIn { scheduleProactiveRefresh() }
        // If signed in but no SAPISID, attempt to obtain it in the background.
        // Trigger even when accessToken is nil (expired) — fetchYouTubeWebCookies
        // calls validAccessToken() which refreshes the token if needed before
        // making any API requests (OAuthLogin → Multilogin).
        if isSignedIn && sapisid == nil {
            Task { await self.fetchYouTubeWebCookies() }
        }
    }

    func clearKeychain() {
        accounts = []
        activeAccountID = nil
        Task { await tokenManager.clearToken() }
    }
}
