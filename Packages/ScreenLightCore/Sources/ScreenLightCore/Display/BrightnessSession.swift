import Foundation

/// Sole owner of system brightness overrides (DECISIONS D-08).
///
/// - `acquire` captures the current system brightness as the baseline *before* writing.
/// - `update` writes only when the target changes (no continuous writes).
/// - `relinquish` restores the baseline exactly once; the next `acquire` recaptures, so a
///   baseline changed outside the app while we were away is never overwritten with a stale one.
/// - External changes while acquired (observed through the brightness notification) always
///   become the restore baseline. A *decrease* is respected: the session stops writing until the
///   user adjusts intensity again ("do not fight the system"). An *increase while active* —
///   typically auto-brightness reacting to room light — would make the light brighter than the
///   user chose, so the light's level is re-asserted, at most once per `reassertInterval`
///   (DECISIONS D-08 risk b). Changes made while inactive (Control Center) are handled by
///   `reconcileAfterInactive`.
@MainActor
public final class BrightnessSession {
    public static let epsilon = 0.01
    /// Notifications this soon after our own write are attributed to that write (hardware ramps).
    public static let ownWriteGrace = 0.75
    /// Minimum spacing of re-assertions against external increases (bounded, never a write loop).
    public static let reassertInterval = 2.0

    private let driver: DisplayDriver
    private let clock: MonotonicClock
    public private(set) var baseline: Double?
    public private(set) var lastWritten: Double?
    public private(set) var yieldedToExternalChange = false
    private var lastWriteTime: Double = -.infinity
    private var lastReassertTime: Double = -.infinity
    /// When a rate-limited re-assertion is due (host calls `tick()`), or nil.
    public private(set) var reassertDue: Double?

    public init(driver: DisplayDriver, clock: MonotonicClock) {
        self.driver = driver
        self.clock = clock
    }

    public var isAcquired: Bool { baseline != nil }

    public func acquire(target: Double) {
        guard baseline == nil else { update(target: target, userInitiated: false); return }
        baseline = driver.brightness.unitClamped
        yieldedToExternalChange = false
        lastWritten = nil
        reassertDue = nil
        write(target)
    }

    public func update(target: Double, userInitiated: Bool) {
        guard baseline != nil else { return }
        if yieldedToExternalChange {
            guard userInitiated else { return }
            yieldedToExternalChange = false
        }
        if let lastWritten, abs(lastWritten - target) < 1e-4 { return }
        write(target)
    }

    /// Restores the baseline. With `allowBrightening == false` (interruptions while our light is
    /// still visible) the restore is skipped when it would make the visible screen brighter.
    /// Returns true if the session was released.
    @discardableResult
    public func relinquish(allowBrightening: Bool) -> Bool {
        guard let baseline else { return false }
        let current = lastWritten ?? driver.brightness
        if !allowBrightening && baseline > current + BrightnessSession.epsilon { return false }
        driver.setBrightness(baseline)
        self.baseline = nil
        lastWritten = nil
        yieldedToExternalChange = false
        reassertDue = nil
        return true
    }

    /// Call when the system reports a brightness change. `whileActive`: the scene is active, so
    /// the change did not come from Control Center or another overlay the user is operating.
    public func externalChangeObserved(whileActive: Bool = false) {
        guard baseline != nil else { return }
        let value = driver.brightness.unitClamped
        if clock.uptime - lastWriteTime < BrightnessSession.ownWriteGrace {
            // Probably our own write's echo or ramp — but a rise above our level could also be
            // auto-brightness. Re-check once the grace is over (tick re-reads the screen).
            if whileActive, let lastWritten, value > lastWritten + BrightnessSession.epsilon {
                let due = max(lastWriteTime + BrightnessSession.ownWriteGrace,
                              lastReassertTime + BrightnessSession.reassertInterval)
                reassertDue = min(reassertDue ?? due, due)
            }
            return
        }
        guard let lastWritten, abs(value - lastWritten) > BrightnessSession.epsilon else { return }
        baseline = value
        if whileActive && value > lastWritten {
            let now = clock.uptime
            if now - lastReassertTime >= BrightnessSession.reassertInterval {
                reassert(now: now)
            } else {
                reassertDue = lastReassertTime + BrightnessSession.reassertInterval
            }
            return
        }
        self.lastWritten = value
        yieldedToExternalChange = true
    }

    /// The scene stopped being active (Control Center, banners): the user may be operating the
    /// system slider, so a scheduled re-assertion must not fire.
    public func cancelPendingReassert() {
        reassertDue = nil
    }

    /// Host-driven deadline for a rate-limited re-assertion.
    public func tick() {
        guard let due = reassertDue, clock.uptime >= due - 1e-9 else { return }
        reassertDue = nil
        guard baseline != nil, let lastWritten else { return }
        let value = driver.brightness.unitClamped
        guard value > lastWritten + BrightnessSession.epsilon else { return }
        baseline = value                     // the system's new level is what leaving restores
        reassert(now: clock.uptime)
    }

    private func reassert(now: Double) {
        guard let lastWritten else { return }
        reassertDue = nil
        lastReassertTime = now
        write(lastWritten)
    }

    /// On returning to active without having relinquished: if brightness drifted while inactive
    /// (e.g. Control Center slider), adopt it as the baseline and re-apply our target.
    public func reconcileAfterInactive(target: Double) {
        guard baseline != nil else { acquire(target: target); return }
        let value = driver.brightness.unitClamped
        let outsideGrace = clock.uptime - lastWriteTime >= BrightnessSession.ownWriteGrace
        if outsideGrace, let lastWritten, abs(value - lastWritten) > BrightnessSession.epsilon {
            baseline = value
        }
        yieldedToExternalChange = false
        reassertDue = nil
        self.lastWritten = nil
        write(target)
    }

    private func write(_ target: Double) {
        let t = target.unitClamped
        driver.setBrightness(t)
        lastWritten = t
        lastWriteTime = clock.uptime
    }
}
