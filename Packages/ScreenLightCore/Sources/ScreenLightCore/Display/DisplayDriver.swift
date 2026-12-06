import Foundation

/// Native display side effects. Live implementation: App/ScreenLight/Platform/UIKitDisplayDriver.swift.
/// Tests use FakeDisplayDriver. The BrightnessSession is the only caller (single brightness owner).
@MainActor
public protocol DisplayDriver: AnyObject {
    /// Current system screen brightness, 0...1.
    var brightness: Double { get }
    func setBrightness(_ value: Double)
    func setIdleTimerDisabled(_ disabled: Bool)
}

/// Monotonic clocks, injected so every timing rule is testable without sleeping.
public protocol MonotonicClock: Sendable {
    /// Seconds on the same base as UITouch.timestamp (pauses while the device sleeps).
    var uptime: Double { get }
    /// Seconds that keep counting while the device sleeps (sleep-timer deadlines).
    var continuous: Double { get }
}

public struct SystemClock: MonotonicClock {
    public init() {}
    public var uptime: Double { ProcessInfo.processInfo.systemUptime }
    /// Darwin CLOCK_MONOTONIC continues to advance while the system is asleep.
    public var continuous: Double { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC)) / 1_000_000_000 }
}

/// The controller asks to be woken at an uptime deadline; the host schedules one callback.
@MainActor
public protocol WakeScheduler: AnyObject {
    /// Replaces any previously requested wake. nil cancels.
    func scheduleWake(atUptime deadline: Double?)
}

public enum HapticKind: Equatable, Sendable {
    case limit, landmark, toggle, lock, selection
}

@MainActor
public protocol HapticsDriver: AnyObject {
    func play(_ kind: HapticKind)
}
