import FirebaseCore
import FirebaseCrashlytics
import SmartTubeIOS
import SmartTubeIOSCore
import SwiftUI
import os

/// Unified entry point for iOS, iPadOS and macOS.
@main
struct AppEntry: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    // Declared without default values so that init() can call FirebaseApp.configure()
    // before any of these objects are instantiated. @State default values are evaluated
    // before init() runs, which would trigger Firebase before it is configured.
    @State private var api: InnerTubeAPI
    @State private var authService: AuthService
    @State private var browseViewModel: BrowseViewModel
    @State private var searchViewModel: SearchViewModel
    @State private var settingsStore: SettingsStore
    @State private var playerStateStore: PlayerStateStore
    @State private var tosPlayerStateStore: TOSPlayerStateStore
    @State private var playerRouter: PlayerRouter
    @State private var networkCostMonitor = NetworkCostMonitor()
    @State private var deepLinkLaunchArgConsumed = false
    @State private var pendingVideoArgConsumed = false
    @State private var channelDeepLinkConsumed = false
    @State private var queueInjectConsumed = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var watchLaterAlert: WatchLaterAlert?
    private struct WatchLaterAlert: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    private static let appGroup = "group.com.void.smarttube"
    private static let pendingKey = "pendingVideoID"
    private static let pendingWatchLaterKey = "pendingWatchLaterVideoID"
    private static let pendingQueueKey = "pendingQueueVideoID"
    private static let pendingRSSFeedKey = "pendingRSSFeedURL"

    init() {
        // #92: read the setting before configuring Firebase (and before constructing
        // anything below that might log through CrashlyticsLogger) so that when
        // analytics are disabled, FirebaseApp.configure() is never called at all —
        // no network calls at startup, fixing the delay some users saw when analytics
        // domains are DNS-blocked. CrashlyticsLogger.isEnabled must be set first so its
        // methods know to skip Crashlytics.crashlytics() instead of hitting the fatal
        // "default app not configured" error.
        let settingsStore = SettingsStore()
        // A build from a fresh clone ships the .example plist, whose placeholder app ID
        // makes FirebaseApp.configure() throw at launch.
        let hasFirebaseConfig = FirebaseOptions.defaultOptions()?.googleAppID.contains("YOUR_") == false
        CrashlyticsLogger.isEnabled = !settingsStore.settings.disableAnalytics && hasFirebaseConfig
        if CrashlyticsLogger.isEnabled {
            FirebaseApp.configure()
        }
        let poTokenProvider: (any PoTokenProvider)? = {
            if let url = settingsStore.settings.poTokenServiceURL {
                return ServerPoTokenProvider(serviceURL: url)
            }
            return BotGuardClient()
        }()
        // Thumbnails (AsyncImage) go through URLSession.shared; the default cache is too
        // small to keep a scrolled-past feed's images.
        URLCache.shared = URLCache(memoryCapacity: 64 << 20, diskCapacity: 256 << 20)
        // Auth first so the API starts with the stored token: requests made before the
        // accessToken onChange lands are already signed in.
        let authService = AuthService()
        // `--uitesting-sign-out`: clears the in-memory session (keychain kept, so the next
        // cold start is signed in again) before anything reads the token.
        if ProcessInfo.processInfo.arguments.contains("--uitesting-sign-out") { authService.clearSession() }
        let api = InnerTubeAPI(authToken: authService.accessToken, poTokenProvider: poTokenProvider)
        // Phase 3b: activate the cached remote client config and refresh it in the background.
        Task { await ClientConfigStore.shared.refresh() }
        _api = State(initialValue: api)
        _authService = State(initialValue: authService)
        _searchViewModel = State(initialValue: SearchViewModel(api: api))
        let browseViewModel = BrowseViewModel(api: api)
        _browseViewModel = State(initialValue: browseViewModel)
        _settingsStore = State(initialValue: settingsStore)
        let playerStateStore = PlayerStateStore(api: api)
        let tosPlayerStateStore = TOSPlayerStateStore()
        _playerStateStore = State(initialValue: playerStateStore)
        _tosPlayerStateStore = State(initialValue: tosPlayerStateStore)
        _playerRouter = State(
            initialValue: PlayerRouter(
                playerState: playerStateStore,
                tosState: tosPlayerStateStore
            ))
        // Task #353: keep the Home Screen widget's snapshot in step with the Home page.
        HomeWidgetPublisher.attach(to: browseViewModel)

        // --uitesting-force-stream-method=<method>: restricts exhaustiveRetry to a
        // single named stream-fetching client.  Written here (main thread, before any
        // concurrent work) so the nonisolated(unsafe) static is safe to read later.
        if let arg = ProcessInfo.processInfo.arguments
            .first(where: { $0.hasPrefix("--uitesting-force-stream-method=") })
        {
            let method = String(arg.dropFirst("--uitesting-force-stream-method=".count))
            if !method.isEmpty {
                StreamMethodProbeSupport.forcedStreamMethod = method
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                // YouTube red as the app-wide selection colour (tab bar, toggles, links).
                .tint(.red)
                .environment(authService)
                .environment(browseViewModel)
                .environment(searchViewModel)
                .environment(settingsStore)
                .environment(\.innerTubeAPI, api)
                .environment(playerStateStore)
                .environment(tosPlayerStateStore)
                .environment(playerRouter)
                // The view model keeps a copy of the settings; a change made while
                // the player is up (the watch page's Autoplay switch) must reach it.
                .onChange(of: settingsStore.settings, initial: true) { _, settings in
                    playerStateStore.vm.updateSettings(settings)
                }
                .onChange(of: authService.accessToken, initial: true) { _, newToken in
                    playerStateStore.vm.updateAuthToken(newToken)
                    Task {
                        await api.setAuthToken(newToken)
                        await browseViewModel.updateAuthToken(newToken)
                    }
                }
                // Signed in, launch-time refresh failed: Featured would otherwise wait for a token.
                .onChange(of: authService.tokenRefreshFailed) { _, failed in
                    if failed { browseViewModel.authTokenUnavailable() }
                }
                .onChange(of: authService.sapisid, initial: true) { _, newSapisid in
                    playerStateStore.vm.updateSAPISID(newSapisid)
                    Task { await api.setSAPISID(newSapisid) }
                }
                .onChange(of: networkCostMonitor.isCostly, initial: true) { _, costly in
                    playerStateStore.vm.updateNetworkCost(isCostly: costly)
                }
                // --uitesting-slow-animations: quarter-speed window layers so QA
                // recordings can inspect transitions frame by frame.
                .onChange(of: scenePhase, initial: true) { _, phase in
                    guard phase == .active,
                        ProcessInfo.processInfo.arguments.contains("--uitesting-slow-animations")
                    else { return }
                    for scene in UIApplication.shared.connectedScenes {
                        (scene as? UIWindowScene)?.windows.forEach { $0.layer.speed = 0.25 }
                    }
                }
                .onChange(of: settingsStore.settings.historyState, initial: true) { _, newState in
                    browseViewModel.updateHistoryEnabled(newState == .enabled)
                }
                .onChange(of: settingsStore.settings.perDeviceRecommendationsEnabled) { _, enabled in
                    Task {
                        if !enabled { await api.resetVisitorData() }
                        browseViewModel.loadContent(refresh: true, source: "perDeviceRecommendationsChanged")
                    }
                }
                .onOpenURL { url in handleOpenURL(url) }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .active {
                        consumePendingVideoID()
                        consumePendingVideoFromLaunchArgs()
                        consumeDeepLinkFromLaunchArgs()
                        consumeChannelDeepLinkFromLaunchArgs()
                        consumeQueueInjectFromLaunchArgs()
                        consumeBotGuardProbeFromLaunchArgs()
                        authService.handleForeground()
                        browseViewModel.refreshIfStale()
                        consumePendingRSSFeedURL()
                        consumePendingWatchLaterID()
                        consumePendingQueueVideoID()
                        // Full screen too: the cover's UIKit-hosted PlayerView never sees
                        // scenePhase changes, so Background play off had no effect (QA-039).
                        if playerStateStore.presentation != .hidden {
                            playerStateStore.vm.handleForeground()
                        }
                    } else if phase == .background {
                        // PiP keeps playing in the background regardless of the setting.
                        if playerStateStore.presentation != .hidden, !playerStateStore.isPiPActive {
                            playerStateStore.vm.handleBackground()
                        }
                    }
                }
                .alert(item: $watchLaterAlert) { item in
                    Alert(
                        title: Text(item.title),
                        message: Text(item.message),
                        dismissButton: .default(Text("OK"))
                    )
                }
        }
    }

    // MARK: - URL handling

    @MainActor
    private func handleOpenURL(_ url: URL) {
        // smarttube://video/ID and smarttube://watch?v=ID come from the Share Extension, the
        // widget and hand-built links (#84).
        guard let videoID = SmartTubeURLScheme.videoID(from: url) else { return }
        os.Logger(subsystem: "com.void.smarttube.app", category: "DeepLink")
            .notice("handleOpenURL \(url.absoluteString, privacy: .public)")
        // Use video ID as placeholder title during UI testing so player.titleLabel
        // has non-empty text and is visible to XCTest in the AX tree from the moment
        // the player opens, before the API call returns the real title.
        let isUITesting = ProcessInfo.processInfo.arguments.contains("--uitesting")
        openVideo(Video(id: videoID, title: isUITesting ? videoID : "", channelTitle: ""))
    }

    @MainActor
    private func openVideo(_ video: Video) {
        // While a full-screen player is up, UIKit has removed the main SwiftUI view from the
        // window and its updates are paused, so MainTabView's onChange(of: deepLinkedVideo)
        // would not run until the player closed: a widget / Share Extension link opened
        // while watching did nothing. Route straight to the player instead.
        if playerStateStore.presentation == .fullScreen || tosPlayerStateStore.presentation == .fullScreen {
            playerRouter.open(video: video, api: api)
        } else {
            browseViewModel.deepLinkedVideo = video
        }

        // Clear the App Group pending key so consumePendingVideoID() does not replay
        // this video on the next cold start. When the app is already active, scenePhase
        // never transitions to .active, so the onChange handler never fires —
        // handleOpenURL is the only thing that runs, and it must clean up the key itself.
        if let defaults = UserDefaults(suiteName: Self.appGroup) {
            defaults.removeObject(forKey: Self.pendingKey)
            defaults.synchronize()
        }
    }

    // MARK: - App Group pending video (from Share Extension)

    @MainActor
    private func consumePendingVideoID() {
        guard let defaults = UserDefaults(suiteName: Self.appGroup),
            let videoID = defaults.string(forKey: Self.pendingKey),
            !videoID.isEmpty
        else { return }

        defaults.removeObject(forKey: Self.pendingKey)
        defaults.synchronize()
        browseViewModel.deepLinkedVideo = Video(id: videoID, title: "", channelTitle: "")
    }

    // MARK: - App Group Watch Later queue (from Share Extension)

    @MainActor
    private func consumePendingWatchLaterID() {
        guard let defaults = UserDefaults(suiteName: Self.appGroup),
            let videoID = defaults.string(forKey: Self.pendingWatchLaterKey),
            !videoID.isEmpty
        else { return }

        defaults.removeObject(forKey: Self.pendingWatchLaterKey)
        defaults.synchronize()
        let token = authService.accessToken
        guard token != nil else {
            watchLaterAlert = WatchLaterAlert(
                title: "Sign In Required",
                message: "Please sign in to save videos to Watch Later."
            )
            return
        }
        Task {
            // On cold start the authService onChange Task that calls api.setAuthToken
            // may not have run yet. Set the token explicitly here so the API call
            // always has credentials regardless of Task scheduling order.
            await api.setAuthToken(token)
            do {
                try await api.addToWatchLater(videoId: videoID)
                watchLaterAlert = WatchLaterAlert(
                    title: "Saved to Watch Later",
                    message: "The video was added to your Watch Later playlist."
                )
            } catch {
                watchLaterAlert = WatchLaterAlert(
                    title: "Could Not Save",
                    message: error.localizedDescription
                )
            }
        }
    }

    @MainActor
    private func consumePendingQueueVideoID() {
        guard let defaults = UserDefaults(suiteName: Self.appGroup),
            let videoID = defaults.string(forKey: Self.pendingQueueKey),
            !videoID.isEmpty
        else { return }

        defaults.removeObject(forKey: Self.pendingQueueKey)
        defaults.synchronize()
        Task {
            await CurrentQueueStore.shared.append(Video(id: videoID, title: "", channelTitle: ""))
        }
    }

    // MARK: - App Group pending RSS feed (from Share Extension)

    @MainActor
    private func consumePendingRSSFeedURL() {
        guard let defaults = UserDefaults(suiteName: Self.appGroup),
            let urlString = defaults.string(forKey: Self.pendingRSSFeedKey),
            !urlString.isEmpty,
            let feedURL = URL(string: urlString)
        else { return }

        defaults.removeObject(forKey: Self.pendingRSSFeedKey)
        defaults.synchronize()
        Task {
            let title = RSSFeedInfo.channelId(from: feedURL).map { "Channel \($0)" } ?? "RSS Feed"
            let feed = RSSFeedInfo(title: title, feedURL: feedURL)
            await RSSFeedStore.shared.addFeed(feed)
        }
    }

    /// Handles `--uitesting-deeplink-video=<id>` launch argument.
    ///
    /// Simulates a `smarttube://video/<id>` deep link
    /// by re-opening the URL through `UIApplication.shared.open(_:)`. This goes through
    /// the registered `onOpenURL` handler, which fires after the view hierarchy is
    /// fully set up — avoiding the timing issue of setting `deepLinkedVideo` directly
    /// during the initial scene-phase `.active` callback.
    @MainActor
    private func consumeDeepLinkFromLaunchArgs() {
        guard !deepLinkLaunchArgConsumed else { return }
        let args = ProcessInfo.processInfo.arguments
        guard let arg = args.first(where: { $0.hasPrefix("--uitesting-deeplink-video=") }) else { return }
        let videoID = String(arg.dropFirst("--uitesting-deeplink-video=".count))
        guard !videoID.isEmpty, let deepLink = URL(string: "smarttube://video/\(videoID)") else { return }
        deepLinkLaunchArgConsumed = true
        Task { @MainActor in
            // If the user is signed in but the access token is still being refreshed
            // (expired on cold start), wait up to 5 s for the proactive refresh to
            // finish before opening the video URL. Without this wait, exhaustiveRetry
            // runs with hasAuthToken=false and falls back to muxed-only quality,
            // causing DASH quality-switch tests to fail even on an authenticated simulator.
            if authService.isSignedIn, authService.accessToken == nil {
                for _ in 0..<50 {
                    try? await Task.sleep(nanoseconds: 100_000_000)  // 100 ms
                    if authService.accessToken != nil { break }
                }
            }
            let isUITesting = ProcessInfo.processInfo.arguments.contains("--uitesting")
            if isUITesting {
                // On cold-start simulator launches, UIApplication.shared.open() can
                // race against the view hierarchy not yet being fully mounted, causing
                // the URL to be silently dropped.  Set deepLinkedVideo directly instead,
                // with a brief 0.5 s settling delay so landscapePlayerCover is registered.
                // Use the video ID as the placeholder title so player.titleLabel has
                // non-empty text immediately (empty Text is pruned from the AX tree).
                try? await Task.sleep(nanoseconds: 500_000_000)  // 0.5 s
                browseViewModel.deepLinkedVideo = Video(id: videoID, title: videoID, channelTitle: "")
            } else {
                await UIApplication.shared.open(deepLink)
            }
        }
    }

    /// Handles `--uitesting-inject-queue-video-ids=<id1,id2,...>` launch argument.
    ///
    /// Populates `CurrentQueueStore` with the given video IDs in order so UI tests
    /// can exercise queue auto-advance and prefetch behaviour without navigating
    /// through the full Library UI. The first video is also opened via deeplink
    /// so the player starts automatically. Fires only once per launch.
    @MainActor
    private func consumeQueueInjectFromLaunchArgs() {
        guard !queueInjectConsumed else { return }
        let args = ProcessInfo.processInfo.arguments
        guard let arg = args.first(where: { $0.hasPrefix("--uitesting-inject-queue-video-ids=") }) else { return }
        let raw = String(arg.dropFirst("--uitesting-inject-queue-video-ids=".count))
        let ids = raw.split(separator: ",").map(String.init).filter { !$0.isEmpty }
        guard !ids.isEmpty else { return }
        queueInjectConsumed = true
        Task {
            // Use the video ID as a placeholder title so player.titleLabel is non-empty
            // from the moment each video starts loading. This allows UI tests to detect
            // video transitions via title changes (prevLabel != currentLabel) even before
            // the real title arrives from the /player API response.
            let videos = ids.map { Video(id: $0, title: $0, channelTitle: "") }
            await CurrentQueueStore.shared.replaceAll(with: videos)
            // Use videoAt(index: 0) so the Video carries the queue playlistId and
            // playlistIndex — required for the prefetch trigger in load(video:).
            if let firstQueued = await CurrentQueueStore.shared.videoAt(index: 0) {
                await MainActor.run {
                    browseViewModel.deepLinkedVideo = firstQueued
                }
            }
        }
    }

    /// Handles `--uitesting-pending-video=<id>` launch argument.
    ///
    /// Simulates the App Group path: `consumePendingVideoID()` reads `pendingVideoID`
    /// from `UserDefaults(suiteName: appGroup)` after the Share Extension writes it.
    /// In XCUITest the test process cannot write to a shared app group container, so
    /// this launch argument exercises the same `browseViewModel.deepLinkedVideo` code
    /// path without touching UserDefaults at all. Fires only once per launch.
    @MainActor
    private func consumePendingVideoFromLaunchArgs() {
        guard !pendingVideoArgConsumed else { return }
        let args = ProcessInfo.processInfo.arguments
        guard let arg = args.first(where: { $0.hasPrefix("--uitesting-pending-video=") }) else { return }
        let videoID = String(arg.dropFirst("--uitesting-pending-video=".count))
        guard !videoID.isEmpty else { return }
        pendingVideoArgConsumed = true
        browseViewModel.deepLinkedVideo = Video(id: videoID, title: "", channelTitle: "")
    }

    /// Handles `--uitesting-deeplink-channel=<channelId>` launch argument.
    ///
    /// Posts `.openChannel` via NotificationCenter so the active navigation host
    /// (the selected tab in MainTabView) pushes `ChannelView` directly,
    /// bypassing the need to navigate through the player or search results.
    /// Fires only once per launch so repeated `.active` transitions are no-ops.
    @MainActor
    private func consumeChannelDeepLinkFromLaunchArgs() {
        guard !channelDeepLinkConsumed else { return }
        let args = ProcessInfo.processInfo.arguments
        guard let arg = args.first(where: { $0.hasPrefix("--uitesting-deeplink-channel=") }) else { return }
        let channelID = String(arg.dropFirst("--uitesting-deeplink-channel=".count))
        guard !channelID.isEmpty else { return }
        channelDeepLinkConsumed = true
        // Wrap in a Task to yield one run-loop tick so MainTabView's
        // onReceive(.openChannel) handler is registered before the notification fires.
        Task { @MainActor in
            NotificationCenter.default.post(
                name: Notification.Name("com.smarttube.openChannel"),
                object: nil,
                userInfo: ["channelId": channelID, "channelTitle": ""]
            )
        }
    }

    /// Handles `--uitesting-botguard-probe=<videoId>` launch argument.
    ///
    /// Runs the full BotGuardClient pipeline (Phases 1-5) for the given videoId in a
    /// background task and logs the result. Intended for testing the WAA Create
    /// descramble fix (Option A) without wiring BotGuardClient into the production
    /// playback path.
    ///
    /// Log signatures to look for (AGENT-POST-RUN-CHECK):
    ///   Phase 1 ✅  "[BotGuard] challenge ok, globalName='...' jsLen=..."
    ///   Full ✅     "[BotGuardProbe] ✅ PIPELINE COMPLETE tokenLen=... videoId=..."
    ///   Full ❌     "[BotGuardProbe] ❌ PIPELINE FAILED error=... videoId=..."
    @MainActor
    private func consumeBotGuardProbeFromLaunchArgs() {
        let args = ProcessInfo.processInfo.arguments
        guard let arg = args.first(where: { $0.hasPrefix("--uitesting-botguard-probe=") }) else { return }
        let videoID = String(arg.dropFirst("--uitesting-botguard-probe=".count))
        guard !videoID.isEmpty else { return }
        // Use fully-qualified os.Logger to avoid type ambiguity with SmartTubeIOS imports.
        let probeLog = os.Logger(subsystem: "com.void.smarttube.app", category: "BotGuardProbe")
        probeLog.notice("[BotGuardProbe] 🔵 starting probe for videoId=\(videoID)")
        Task.detached {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            let resultURL = docs?.appendingPathComponent("bg_probe_result.txt")
            // Write "started" immediately so we know the task launched.
            try? "STARTED\nvideoId=\(videoID)\n".write(to: resultURL!, atomically: true, encoding: .utf8)
            let client = BotGuardClient()
            do {
                let token = try await client.token(for: videoID)
                let hasMinter = client.lastRunHasMinter
                let itLen = client.lastRunIntegrityTokenLen
                probeLog.notice(
                    "[BotGuardProbe] ✅ PIPELINE COMPLETE tokenLen=\(token.count) hasMinter=\(hasMinter) integrityTokenLen=\(itLen) videoId=\(videoID)"
                )
                if let url = resultURL {
                    let result =
                        "SUCCESS\ntokenLen=\(token.count)\nhasMinter=\(hasMinter)\nintegrityTokenLen=\(itLen)\nvideoId=\(videoID)\n"
                    try? result.write(to: url, atomically: true, encoding: .utf8)
                }
            } catch {
                probeLog.notice(
                    "[BotGuardProbe] ❌ PIPELINE FAILED error=\(String(describing: error)) videoId=\(videoID)")
                if let url = resultURL {
                    let result = "FAILED\nerror=\(error)\nvideoId=\(videoID)\n"
                    try? result.write(to: url, atomically: true, encoding: .utf8)
                }
            }
        }
    }
}
