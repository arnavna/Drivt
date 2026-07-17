import Foundation

/// Thrown by `withTimeout` when `operation` doesn't finish before the
/// deadline — a stand-in for the fact that `NWPathMonitor`/`isConnected`
/// (see `NetworkMonitor`) can't detect a "technically connected but
/// effectively dead" link (severe congestion, a cellular link dropping
/// packets): the OS reports a route exists, but the request itself can
/// still stall out on URLSession's much longer default timeout (~60s).
struct TimeoutError: Error {}

/// Races `operation` against a fixed deadline, throwing `TimeoutError` if
/// it loses. `operation`'s task is cancelled on timeout (cooperative —
/// same as any other Task cancellation in this app), so an
/// already-in-flight URLSession request gets torn down rather than left
/// running in the background after the caller's moved on.
func withTimeout<T: Sendable>(
    seconds: TimeInterval,
    operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await operation() }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            throw TimeoutError()
        }
        defer { group.cancelAll() }
        return try await group.next()!
    }
}
