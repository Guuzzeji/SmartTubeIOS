import SmartTubeIOSCore
import SwiftUI

// MARK: - SubscriptionsView
//
// Signed in: FEsubscriptions. Signed out: the on-device LocalSubscriptionFeedService
// feed of followed channels. Both come from BrowseViewModel `.subscriptions`.

struct SubscriptionsView: View {
    @Environment(\.innerTubeAPI) private var api

    var body: some View {
        SectionFeedView(
            .subscriptions, title: "Subscriptions", accessibilityID: AccessibilityID.Feed.subscriptions, api: api,
            empty: .init(
                title: "No subscriptions yet",
                text: "New videos from channels you subscribe to appear here",
                symbol: AppSymbol.subscriptions),
            showsSearchShortcut: true
        )
        .compactTabTitle("Subscriptions")
    }
}
