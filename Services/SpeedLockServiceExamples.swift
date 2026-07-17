import Foundation
import CoreLocation

#if DEBUG
/// Testable examples for `SpeedLockDecision`/`SpeedLockAuthorizationHandling`
/// (pure, synchronous) and `SpeedLockService` (the real class, driven via
/// its `ingest`/`forceRelock` test seams instead of a real
/// `CLLocationManager`, which can't be puppeted in a lightweight check).
///
/// There's no XCTest target in this project yet, so these are plain
/// assertion-style checks rather than `XCTestCase`s — call
/// `runSpeedLockSelfChecks()` from anywhere in a debug build (e.g.
/// temporarily from `StealthStartupApp.init()`, or a debug-menu button)
/// and inspect the returned failure descriptions (empty array = everything
/// passed). If a real test target gets added later, each `check` below
/// maps almost directly onto an `XCTAssert*`.
enum SpeedLockServiceExamples {

    /// A fixture `CLLocation` with every field the reliability check
    /// inspects independently controllable, so each unreliable-data case
    /// can be tested in isolation.
    private static func makeLocation(
        speed: CLLocationSpeed = 0,
        speedAccuracy: CLLocationSpeedAccuracy = 1,
        horizontalAccuracy: CLLocationAccuracy = 5,
        timestamp: Date = Date()
    ) -> CLLocation {
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            altitude: 0,
            horizontalAccuracy: horizontalAccuracy,
            verticalAccuracy: 5,
            course: 0,
            courseAccuracy: 1,
            speed: speed,
            speedAccuracy: speedAccuracy,
            timestamp: timestamp
        )
    }

    /// mph -> m/s, the inverse of `SpeedLockService`'s own conversion —
    /// lets fixtures be written in the unit the requirement is specified in.
    private static func metersPerSecond(fromMPH mph: Double) -> CLLocationSpeed {
        mph / 2.236936
    }

    @MainActor
    static func run() -> [String] {
        var failures: [String] = []
        func check(_ name: String, _ condition: @autoclosure () -> Bool) {
            if !condition() { failures.append("FAILED: \(name)") }
        }

        let threshold = SpeedLockService.lockThresholdMPH
        let hold = SpeedLockService.unlockHoldDuration
        let t0 = Date()

        // --- Threshold (pure SpeedLockDecision) ---

        let atThreshold = SpeedLockDecision.next(
            state: .lockedAndIdle, speedMPH: threshold, now: t0, threshold: threshold, holdDuration: hold
        )
        check("exactly at threshold locks immediately", atThreshold.isLocked && atThreshold.unlockDeadline == nil)

        let justBelow = SpeedLockDecision.next(
            state: .lockedAndIdle, speedMPH: threshold - 0.1, now: t0, threshold: threshold, holdDuration: hold
        )
        check("just below threshold doesn't unlock outright", justBelow.isLocked)
        check("just below threshold arms a countdown", justBelow.unlockDeadline == t0.addingTimeInterval(hold))

        // --- Countdown/hold completion ---

        let afterHoldElapsed = SpeedLockDecision.next(
            state: justBelow, speedMPH: 0, now: t0.addingTimeInterval(hold + 0.1),
            threshold: threshold, holdDuration: hold
        )
        check("hold fully elapsed unlocks", !afterHoldElapsed.isLocked)
        check("unlocked state clears the deadline", afterHoldElapsed.unlockDeadline == nil)

        let beforeHoldElapsed = SpeedLockDecision.next(
            state: justBelow, speedMPH: 0, now: t0.addingTimeInterval(hold - 0.1),
            threshold: threshold, holdDuration: hold
        )
        check("hold not yet elapsed stays locked", beforeHoldElapsed.isLocked)

        let staysUnlockedOnceIdle = SpeedLockDecision.next(
            state: afterHoldElapsed, speedMPH: 0, now: t0.addingTimeInterval(hold + 1),
            threshold: threshold, holdDuration: hold
        )
        check(
            "a continuing below-threshold reading doesn't re-arm a countdown once unlocked",
            !staysUnlockedOnceIdle.isLocked && staysUnlockedOnceIdle.unlockDeadline == nil
        )

        // --- Countdown reset ---

        let spikeBeforeUnlock = SpeedLockDecision.next(
            state: justBelow, speedMPH: threshold + 5, now: t0.addingTimeInterval(1),
            threshold: threshold, holdDuration: hold
        )
        check("a speed spike before the hold elapses re-locks", spikeBeforeUnlock.isLocked)
        check("a speed spike clears the in-progress countdown", spikeBeforeUnlock.unlockDeadline == nil)

        let secondCountdown = SpeedLockDecision.next(
            state: spikeBeforeUnlock, speedMPH: 0, now: t0.addingTimeInterval(2),
            threshold: threshold, holdDuration: hold
        )
        check(
            "the countdown restarts from the new below-threshold sample, not the original one",
            secondCountdown.unlockDeadline == t0.addingTimeInterval(2 + hold)
        )
        check(
            "the restarted countdown is strictly later than the original deadline",
            secondCountdown.unlockDeadline! > justBelow.unlockDeadline!
        )

        // --- Unreliable / missing readings (fail safe, never fail open) ---

        check(
            "a nil speed sample falls back to the configured fail-safe default",
            SpeedLockDecision.next(
                state: .lockedAndIdle, speedMPH: nil, now: t0, threshold: threshold, holdDuration: hold
            ) == SpeedLockState.failSafeDefault
        )

        // --- Permission handling (pure mapping) ---

        check(
            "authorizedWhenInUse starts updating",
            SpeedLockAuthorizationHandling.handling(for: .authorizedWhenInUse) == .startUpdating
        )
        check(
            "authorizedAlways starts updating",
            SpeedLockAuthorizationHandling.handling(for: .authorizedAlways) == .startUpdating
        )
        check(
            "notDetermined waits for the prompt",
            SpeedLockAuthorizationHandling.handling(for: .notDetermined) == .waitForPrompt
        )
        check(
            "denied force-locks with no data",
            SpeedLockAuthorizationHandling.handling(for: .denied) == .forceLockNoData
        )
        check(
            "restricted force-locks with no data",
            SpeedLockAuthorizationHandling.handling(for: .restricted) == .forceLockNoData
        )

        // --- SpeedLockService itself: unreliable location fixtures ---

        let service = SpeedLockService()
        check(
            "a fresh service matches the configured fail-safe default",
            service.isLocked == SpeedLockState.failSafeDefault.isLocked
        )

        // Mirrors a camera screen's real onAppear — also makes the later
        // stopMonitoring()/startMonitoring() pair below exercise their
        // real bodies instead of no-op'ing on a never-started guard.
        service.startMonitoring()

        // Drives the service to unlocked as of `now` (two below-threshold
        // samples spanning the full hold, each with `timestamp:` matching
        // its `now:` — otherwise a location's default (real wall-clock)
        // timestamp would read as stale against these synthetic offsets).
        // Returns the `now` used for the second sample, so callers can
        // keep advancing time monotonically afterward.
        @discardableResult
        func unlock(from now: Date) -> Date {
            service.ingest(location: makeLocation(speed: metersPerSecond(fromMPH: 0), timestamp: now), now: now)
            let unlockNow = now.addingTimeInterval(hold + 0.1)
            service.ingest(
                location: makeLocation(speed: metersPerSecond(fromMPH: 0), timestamp: unlockNow), now: unlockNow
            )
            return unlockNow
        }

        /// Drives the service to whichever state is the *opposite* of
        /// `SpeedLockState.failSafeDefault`, so a following unreliable-data
        /// check proves a real transition either way — not just "still
        /// happened to already be there from before" — regardless of how
        /// that flag is currently configured.
        @discardableResult
        func driveToOppositeOfFailSafeDefault(at now: Date) -> Date {
            if SpeedLockState.failSafeDefault.isLocked {
                return unlock(from: now)
            } else {
                service.ingest(
                    location: makeLocation(speed: metersPerSecond(fromMPH: threshold + 5), timestamp: now),
                    now: now
                )
                return now
            }
        }

        // --- Unreliable/missing readings must fall back to the configured
        // fail-safe default from a genuine opposite state, not just "still
        // be there from before" (a bug that failed to apply the fallback
        // on bad data would otherwise slip past these checks unnoticed) ---

        var now = driveToOppositeOfFailSafeDefault(at: t0.addingTimeInterval(10))
        check(
            "driving the service to the opposite of the fail-safe default works",
            service.isLocked != SpeedLockState.failSafeDefault.isLocked
        )

        service.ingest(location: nil, now: now.addingTimeInterval(1))
        check(
            "a failed fix (nil location) falls back to the configured fail-safe default",
            service.isLocked == SpeedLockState.failSafeDefault.isLocked
        )

        now = driveToOppositeOfFailSafeDefault(at: now.addingTimeInterval(2))
        now = now.addingTimeInterval(1)
        service.ingest(
            location: makeLocation(speed: metersPerSecond(fromMPH: 0), speedAccuracy: -1, timestamp: now),
            now: now
        )
        check(
            "negative speedAccuracy falls back to the configured fail-safe default",
            service.isLocked == SpeedLockState.failSafeDefault.isLocked
        )

        now = driveToOppositeOfFailSafeDefault(at: now.addingTimeInterval(2))
        now = now.addingTimeInterval(1)
        service.ingest(
            location: makeLocation(speed: metersPerSecond(fromMPH: 0), horizontalAccuracy: 500, timestamp: now),
            now: now
        )
        check(
            "poor horizontal accuracy falls back to the configured fail-safe default",
            service.isLocked == SpeedLockState.failSafeDefault.isLocked
        )

        now = driveToOppositeOfFailSafeDefault(at: now.addingTimeInterval(2))
        now = now.addingTimeInterval(1)
        service.ingest(
            location: makeLocation(speed: metersPerSecond(fromMPH: 0), timestamp: now.addingTimeInterval(-30)),
            now: now
        )
        check(
            "a stale timestamp falls back to the configured fail-safe default",
            service.isLocked == SpeedLockState.failSafeDefault.isLocked
        )

        // --- App lifecycle: backgrounding can't preserve a state that
        // contradicts the configured fail-safe default ---

        now = driveToOppositeOfFailSafeDefault(at: now.addingTimeInterval(2))
        check(
            "service can reach the opposite of the fail-safe default ahead of the lifecycle check",
            service.isLocked != SpeedLockState.failSafeDefault.isLocked
        )

        service.forceRelock()
        check(
            "forceRelock (the scene-phase resume hook) resets to the configured fail-safe default regardless of prior state",
            service.isLocked == SpeedLockState.failSafeDefault.isLocked
        )

        // --- Navigation bypass: leaving and reopening the camera ---

        driveToOppositeOfFailSafeDefault(at: now.addingTimeInterval(2))
        check(
            "service can reach the opposite of the fail-safe default again after forceRelock",
            service.isLocked != SpeedLockState.failSafeDefault.isLocked
        )

        service.stopMonitoring()
        service.startMonitoring()
        check(
            "stopMonitoring then startMonitoring (tab close/reopen) always resets to the configured fail-safe default",
            service.isLocked == SpeedLockState.failSafeDefault.isLocked
        )

        return failures
    }
}

@MainActor
func runSpeedLockSelfChecks() -> [String] {
    SpeedLockServiceExamples.run()
}
#endif
