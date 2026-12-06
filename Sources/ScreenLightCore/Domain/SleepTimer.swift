import Foundation

/// Sleep timer on the continuous monotonic clock (counts while the device sleeps / app is
/// backgrounded). Temporary state: never persisted (DECISIONS D-09).
public struct SleepTimer: Equatable, Sendable {
    public let startedAt: Double
    public let duration: Double
    /// Seconds before the deadline over which output fades to minimum. 0 = no fade.
    public let fadeDuration: Double

    public init(startedAt: Double, duration: Double, fadeDuration: Double) {
        self.startedAt = startedAt
        self.duration = max(1, duration.isFinite ? duration : 1)
        self.fadeDuration = fadeDuration.clamped(0, self.duration)
    }

    public var deadline: Double { startedAt + duration }

    public func remaining(at now: Double) -> Double { max(0, deadline - now) }

    public func isExpired(at now: Double) -> Bool { now >= deadline }

    /// 1 before the fade window, falling linearly to 0 at the deadline. Monotonic non-increasing.
    public func fadeFactor(at now: Double) -> Double {
        guard fadeDuration > 0 else { return isExpired(at: now) ? 0 : 1 }
        return (remaining(at: now) / fadeDuration).unitClamped
    }

    public func isFading(at now: Double) -> Bool {
        fadeDuration > 0 && !isExpired(at: now) && remaining(at: now) < fadeDuration
    }
}
