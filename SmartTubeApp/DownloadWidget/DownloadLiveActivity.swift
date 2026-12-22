import ActivityKit
import SwiftUI
import WidgetKit
import SmartTubeIOSCore

// Downloading is compiled out (App Store guideline 5.2.3). Define ENABLE_DOWNLOADS to build it.

// MARK: - Widget Bundle entry point

@available(iOS 16.1, *)
@main
struct SmartTubeDownloadWidgetBundle: WidgetBundle {
    var body: some Widget {
        // A widget extension needs at least one StaticConfiguration widget, or SpringBoard
        // fails with "Failed to get descriptors for extensionBundleID". The Home widget is it.
        HomeFeedWidget()
    }
}
