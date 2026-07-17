import Foundation
import CoreLocation
import Combine

/// Pure state for the speed lock — no CoreLocation, no `Task`, no wall-clock
/// waiting. Kept separate from `SpeedLockService` so the threshold/countdown/
/// reset rules are fully synchronous and unit-testable (see
/// `SpeedLockServiceExamples`) without a real device or fake sleeps.
struct SpeedLockState: Equatable {
    var isLocked: Bool
    /// Non-nil only while counting down from a below-threshold reading —
    /// the wall-clock moment the lock is allowed to release. Cleared the
    /// instant a reading at/above the threshold (or an unreliable one)
    /// arrives.
    var unlockDeadline: Date?

    static let lockedAndIdle = SpeedLockState(isLocked: true, unlockDeadline: nil)
    static let unlockedAndIdle = SpeedLockState(isLocked: false, unlockDeadline: nil)

    /// The state used whenever there isn't enough information to trust
    /// "safe" yet — service construction, denied/restricted location
    /// permission, a missing/unreliable reading, and any resume from
    /// backgrounding. Every one of those cases routes through this single
    /// constant so flipping it is a one-line change.
    ///
    /// ⚠️ TESTING ONLY, per explicit instruction — temporarily
    /// `.unlockedAndIdle` instead of `.lockedAndIdle`. Simulator testing
    /// with a static custom location (no simulated GPX route) reports an
    /// invalid/unavailable speed on every single reading, and
    /// backgrounding during manual testing (e.g. switching to Settings to
    /// exercise the permission-denied case) forces a re-lock on every
    /// return — with the real fail-safe default, the feature would be
    /// locked almost permanently in exactly the situations someone
    /// testing it hits constantly. This intentionally weakens the actual
    /// safety guarantee in every "we don't actually know" case (it does
    /// NOT affect a genuinely detected ≥10 mph reading, which always
    /// locks regardless). MUST be flipped back to `.lockedAndIdle` before
    /// shipping/production.
    static let failSafeDefault: SpeedLockState = .unlockedAndIdle
}

/// The actual lock/unlock/reset rule, factored out as a pure function of
/// "what do we know right now" so it can be exercised with synthetic
/// timestamps instead of real waiting.
enum SpeedLockDecision {
    /// - Parameters:
    ///   - speedMPH: `nil` for a missing/unreliable reading — falls back
    ///     to `SpeedLockState.failSafeDefault` rather than assuming either
    ///     way. A genuinely reported speed at/above `threshold` always
    ///     locks regardless of that default.
    static func next(
        state: SpeedLockState,
        speedMPH: Double?,
        now: Date,
        threshold: Double,
        holdDuration: TimeInterval
    ) -> SpeedLockState {
        guard let speedMPH else {
            return .failSafeDefault
        }
        guard speedMPH < threshold else {
            return .lockedAndIdle
        }

        // Already unlocked and idle (no countdown in progress) — a
        // continuing below-threshold reading just stays unlocked, it
        // doesn't re-arm a countdown.
        if !state.isLocked, state.unlockDeadline == nil {
            return .unlockedAndIdle
        }

        if let deadline = state.unlockDeadline {
            // Already counting down — keep the same deadline rather than
            // pushing it out on every below-threshold sample, or it would
            // never elapse as long as updates keep arriving. Once it's
            // passed, unlock and clear it so this state is
            // indistinguishable from any other "unlocked and idle" case.
            if now >= deadline {
                return .unlockedAndIdle
            }
            return SpeedLockState(isLocked: true, unlockDeadline: deadline)
        }

        // Locked with no countdown armed yet — the first below-threshold
        // sample since the last lock; arm a fresh one.
        return SpeedLockState(isLocked: true, unlockDeadline: now.addingTimeInterval(holdDuration))
    }
}

/// How a CoreLocation authorization status should affect the lock —
/// factored out as a pure mapping (rather than inline in `startMonitoring`)
/// specifically so it's testable without a real, fakeable
/// `CLLocationManager.authorizationStatus`.
enum SpeedLockAuthorizationHandling: Equatable {
    /// Permission is granted — start receiving updates.
    case startUpdating
    /// Not yet asked — request it; nothing to do until the prompt resolves.
    case waitForPrompt
    /// Denied/restricted/unknown — no way to verify speed at all, so fall
    /// back to `SpeedLockState.failSafeDefault` rather than guessing
    /// (that's real-fail-safe/locked in production; see its doc comment
    /// for why it's temporarily unlocked for testing right now).
    case forceLockNoData

    static func handling(for status: CLAuthorizationStatus) -> SpeedLockAuthorizationHandling {
        switch status {
        case .authorizedWhenInUse, .authorizedAlways:
            return .startUpdating
        case .notDetermined:
            return .waitForPrompt
        case .denied, .restricted:
            return .forceLockNoData
        @unknown default:
            return .forceLockNoData
        }
    }
}

/// Monitors device speed via CoreLocation while a camera/capture screen is
/// active, and locks the camera out whenever the vehicle is moving at or
/// above `lockThresholdMPH` — see `SpeedLockDecision` for the actual
/// threshold/countdown/reset rule this drives.
///
/// Speed data is never persisted or transmitted: this class only ever
/// holds the single most recent `CLLocation` transiently inside `ingest`,
/// and only publishes the two booleans below — never a coordinate or speed
/// value. Updates only run between `startMonitoring()`/`stopMonitoring()`
/// calls (owned by whichever camera screen is currently active), per the
/// "no unnecessary location updates" requirement.
@MainActor
final class SpeedLockService: NSObject, ObservableObject, CLLocationManagerDelegate {

    static let lockMessage = "Camera unavailable while the vehicle is moving. Please wait until you are safely stopped."

    static let lockThresholdMPH: Double = 10
    static let unlockHoldDuration: TimeInterval = 5
    /// A location older than this is treated as stale/unreliable, never
    /// trusted — covers both a genuinely old fix and the gap right after
    /// the app resumes from background (see `forceRelock`).
    private static let maxLocationAge: TimeInterval = 5
    /// Anything worse than this horizontal accuracy (meters) isn't
    /// trustworthy enough to gate a safety feature on.
    private static let maxHorizontalAccuracy: CLLocationAccuracy = 100
    private static let metersPerSecondToMPH = 2.236936

    /// Camera screens gate preview/capture/entry on this. Before any
    /// reading exists, there's nothing to trust yet — starts at whatever
    /// `SpeedLockState.failSafeDefault` currently is.
    @Published private(set) var isLocked = SpeedLockState.failSafeDefault.isLocked
    /// Set when location permission is denied/restricted, so the UI can
    /// show a way out (Settings) alongside the required lock message
    /// instead of leaving the user permanently stuck with no explanation.
    @Published private(set) var isLocationPermissionDenied = false

    private let manager = CLLocationManager()
    private var state = SpeedLockState.failSafeDefault
    private var unlockTask: Task<Void, Never>?
    private var isMonitoring = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        // Need every update, not just ones past a distance threshold — a
        // stopped car sitting still should keep confirming "still safe",
        // not go quiet.
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .automotiveNavigation
    }

    /// Call when a camera/capture screen becomes active. Idempotent —
    /// only one call site (`CameraSpottingView`) is expected, so a simple
    /// bool guard is enough (no ref-counting needed).
    func startMonitoring() {
        guard !isMonitoring else { return }
        isMonitoring = true
        forceRelock()
        applyAuthorizationHandling(manager.authorizationStatus)
    }

    /// Call when no camera/capture screen is active anymore. Stops
    /// updates entirely — no unnecessary location usage while the camera
    /// isn't in play.
    func stopMonitoring() {
        guard isMonitoring else { return }
        isMonitoring = false
        manager.stopUpdatingLocation()
        // Re-lock on the next start rather than leaving whatever state we
        // happened to end on — reopening the camera always starts
        // fail-safe, never re-uses a stale "was unlocked" state.
        forceRelock()
    }

    /// Cancels any in-flight unlock countdown and resets to
    /// `SpeedLockState.failSafeDefault`. Not `private`: this is both the
    /// scene-phase resume hook (a backgrounded app gets zero location
    /// updates — this app has no background location capability at all —
    /// so any state held across a backgrounding is definitionally stale
    /// the moment it resumes) and the seam `SpeedLockServiceExamples`
    /// uses to verify that behavior.
    func forceRelock() {
        unlockTask?.cancel()
        unlockTask = nil
        state = .failSafeDefault
        isLocked = state.isLocked
    }

    /// Feeds one location sample (or `nil` for a failed/unreliable fix)
    /// through the decision rule and applies the result. Not `private`:
    /// this is the seam `SpeedLockServiceExamples` drives directly with
    /// fixture locations/timestamps, since a real `CLLocationManager`
    /// can't be puppeted in a lightweight check.
    func ingest(location: CLLocation?, now: Date = Date()) {
        let speedMPH = Self.reliableSpeedMPH(from: location, now: now)
        let next = SpeedLockDecision.next(
            state: state,
            speedMPH: speedMPH,
            now: now,
            threshold: Self.lockThresholdMPH,
            holdDuration: Self.unlockHoldDuration
        )
        apply(next, now: now)
    }

    private func apply(_ next: SpeedLockState, now: Date) {
        let deadlineChanged = next.unlockDeadline != state.unlockDeadline
        state = next
        isLocked = next.isLocked

        guard let deadline = next.unlockDeadline, deadlineChanged else {
            if next.unlockDeadline == nil {
                unlockTask?.cancel()
                unlockTask = nil
            }
            return
        }

        // A new countdown just armed — schedule the one real wait in this
        // whole class. Cancelled/superseded the moment another `ingest`
        // call locks again or (in practice, never for the same armed
        // deadline) arms a different one.
        unlockTask?.cancel()
        unlockTask = Task { [weak self] in
            let seconds = deadline.timeIntervalSince(now)
            if seconds > 0 {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            }
            guard !Task.isCancelled else { return }
            guard let self else { return }
            // Only release if this is still the deadline we were counting
            // down to — a lock/relock in between would have already
            // cancelled this task, but guard anyway for safety.
            guard self.state.unlockDeadline == deadline else { return }
            self.state.unlockDeadline = nil
            self.isLocked = false
        }
    }

    private func applyAuthorizationHandling(_ status: CLAuthorizationStatus) {
        switch SpeedLockAuthorizationHandling.handling(for: status) {
        case .startUpdating:
            isLocationPermissionDenied = false
            manager.startUpdatingLocation()
        case .waitForPrompt:
            isLocationPermissionDenied = false
            manager.requestWhenInUseAuthorization()
        case .forceLockNoData:
            isLocationPermissionDenied = true
            forceRelock()
        }
    }

    /// Rejects anything CoreLocation itself flags as unreliable
    /// (negative `speed`/`speedAccuracy` means it couldn't compute a real
    /// value), anything with poor horizontal accuracy, and anything
    /// stale — all treated as "unavailable," never trusted as safe.
    private static func reliableSpeedMPH(from location: CLLocation?, now: Date) -> Double? {
        guard let location else { return nil }
        guard location.speed >= 0, location.speedAccuracy >= 0 else { return nil }
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= maxHorizontalAccuracy else { return nil }
        guard abs(location.timestamp.timeIntervalSince(now)) <= maxLocationAge else { return nil }
        return location.speed * metersPerSecondToMPH
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard self.isMonitoring else { return }
            self.applyAuthorizationHandling(status)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            self.ingest(location: location)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            // Can't trust an unknown speed — fail safe exactly like an
            // unreliable reading would.
            self.ingest(location: nil)
        }
    }
}
