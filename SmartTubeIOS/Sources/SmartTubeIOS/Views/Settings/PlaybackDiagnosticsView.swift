import SmartTubeIOSCore
import SwiftUI

/// Hidden Settings screen: per-source success over the last loads and the active client config.
struct PlaybackDiagnosticsView: View {
    @State private var summaries: [StreamSourceStats.Summary] = []
    @State private var config = ClientConfig.active
    @State private var isRefreshing = false

    var body: some View {
        List {
            Section("Client config") {
                LabeledContent("Version", value: config.configVersion)
                LabeledContent("Source order", value: config.orderedSourceIDs(lastWinner: nil).joined(separator: " → "))
                Button(isRefreshing ? "Refreshing…" : "Refresh client config") {
                    Task {
                        isRefreshing = true
                        config = await ClientConfigStore.shared.refresh(force: true)
                        isRefreshing = false
                    }
                }
                .disabled(isRefreshing)
            }
            Section("Sources (last \(summaries.map(\.attempts).reduce(0, +)) attempts)") {
                if summaries.isEmpty { Text("No loads recorded yet").foregroundStyle(.secondary) }
                ForEach(summaries) { summary in
                    LabeledContent(summary.id) {
                        Text(
                            "\(summary.successRate, format: .percent.precision(.fractionLength(0))) · \(summary.averageSeconds, format: .number.precision(.fractionLength(1))) s · \(summary.attempts)×"
                        )
                        .monospacedDigit()
                    }
                }
            }
        }
        .navigationTitle("Playback diagnostics")
        .task { summaries = await StreamSourceStats.shared.summaries() }
    }
}
