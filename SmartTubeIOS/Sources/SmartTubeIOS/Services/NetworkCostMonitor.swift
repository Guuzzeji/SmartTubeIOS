import Network
import Observation

/// Publishes whether the current network is costly (cellular / hotspot, or Low Data
/// Mode), which caps playback quality at `AppSettings.cellularQuality`.
/// Created once at the composition root (`AppEntry`) and runs for the app's lifetime.
@MainActor
@Observable
public final class NetworkCostMonitor {
    public private(set) var isCostly = false

    public init() {
        Task { [weak self] in
            for await path in NWPathMonitor() {
                let costly = path.isExpensive || path.isConstrained
                guard let self else { return }
                if self.isCostly != costly { self.isCostly = costly }
            }
        }
    }
}
