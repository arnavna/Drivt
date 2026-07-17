import Foundation
import Network
import Combine

/// App-wide reachability signal, backed by `NWPathMonitor`. Single shared
/// instance (`NetworkMonitor.shared`) since one monitor queue is enough for
/// the whole app — callers just read `isConnected` or observe it via
/// Combine (`@Published`).
@MainActor
final class NetworkMonitor: ObservableObject {
    static let shared = NetworkMonitor()

    /// Synchronously readable from anywhere already on the main actor (e.g.
    /// `CameraSpottingViewModel` deciding whether to pivot to the offline
    /// draft flow) without waiting on a path update.
    @Published private(set) var isConnected = true

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "NetworkMonitor")

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                self?.isConnected = path.status == .satisfied
            }
        }
        monitor.start(queue: queue)
    }
}
