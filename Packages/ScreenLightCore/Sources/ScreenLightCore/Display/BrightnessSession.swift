import Foundation

/// Sole owner of system brightness overrides (DECISIONS D-08).
///
/// - `acquire` captures the current system brightness as the baseline *before* writing.
/// - `update` writes only when the target changes (no continuous writes).
/// - `relinquish` restores the baseline exactly once; the next `acquire` recaptures, so a
///   baseline changed outside the app while we were away is never overwritten with a stale one.
/// - External changes while acquired (observed through the brightness notification) are
///   respected: the new value becomes the restore baseline and the session stops writing until
///   the user adjusts intensity again ("do not fight the system").
@MainActor
public final class BrightnessSession {
    public static let epsilon = 0.01
    /// Notifications this soon after our own write are attributed to that write (hardware ramps).
    public static let ownWriteGrace = 0.75

    private let driver: DisplayDriver
    private let clock: MonotonicClock
    public private(set) var baseline: Double?
    public private(set) var lastWritten: Double?
    public private(set) var yieldedToExternalChange = false
    private var lastWriteTime: Double = -.infinity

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
        return true
    }

    /// Call when the system reports a brightness change.
    public func externalChangeObserved() {
        guard baseline != nil else { return }
        let value = driver.brightness.unitClamped
        if clock.uptime - lastWriteTime < BrightnessSession.ownWriteGrace { return }
        guard let lastWritten, abs(value - lastWritten) > BrightnessSession.epsilon else { return }
        baseline = value
        self.lastWritten = value
        yieldedToExternalChange = true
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
