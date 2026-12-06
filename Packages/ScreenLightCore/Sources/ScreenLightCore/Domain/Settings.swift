import Foundation

/// User preferences. Every field has a default and a valid range; `validated()` is the single
/// place ranges are enforced and is applied on decode and on every edit.
public struct Settings: Equatable, Sendable, Codable {
    // Gesture
    public var sensitivity: Double = 1.0          // 0.5...2.0 gain multiplier
    public var momentum: Double = 0.6             // 0...1; 0 disables acceleration and flick-to-end
    // Colour
    public var discreteColor: Bool = false
    public var detentHaptics: Bool = true
    public var warmestColor: Double = 0.0         // custom endpoints, 0...1, gap ≥ minimumSpan
    public var coolestColor: Double = 1.0
    // Intensity limits
    public var minIntensity: Double = 0.0
    public var maxIntensity: Double = 1.0
    // Meters
    public var meterHoldSeconds: Double = 1.0     // 0.3...5
    public var meterOpacity: Double = 0.85        // 0.2...1
    public var showNumbers: Bool = true
    // Feedback & behaviour
    public var haptics: Bool = true
    public var restoreOnLaunch: Bool = true
    public var keepAwake: Bool = true
    // Timer
    public var timerMinutes: Double = 30          // 1...240
    public var timerFade: Bool = true
    public var timerFadeMinutes: Double = 5       // 0.5...60 and ≤ timerMinutes
    // Interface integrity
    /// Opt-in: allows menu text brighter than a very dim light (same hue). Off by default.
    public var readableMenus: Bool = false

    public static let minimumSpan = 0.05

    public static let sensitivityRange = 0.5...2.0
    public static let momentumRange = 0.0...1.0
    public static let meterHoldRange = 0.3...5.0
    public static let meterOpacityRange = 0.2...1.0
    public static let timerMinutesRange = 1.0...240.0
    public static let timerFadeMinutesRange = 0.5...60.0

    public init() {}

    public func validated() -> Settings {
        var s = self
        s.sensitivity = s.sensitivity.clamped(Settings.sensitivityRange.lowerBound, Settings.sensitivityRange.upperBound)
        s.momentum = s.momentum.clamped(0, 1)
        (s.warmestColor, s.coolestColor) = Settings.orderedSpan(s.warmestColor, s.coolestColor, defaults: (0, 1))
        (s.minIntensity, s.maxIntensity) = Settings.orderedSpan(s.minIntensity, s.maxIntensity, defaults: (0, 1))
        s.meterHoldSeconds = s.meterHoldSeconds.clamped(Settings.meterHoldRange.lowerBound, Settings.meterHoldRange.upperBound)
        s.meterOpacity = s.meterOpacity.clamped(Settings.meterOpacityRange.lowerBound, Settings.meterOpacityRange.upperBound)
        s.timerMinutes = s.timerMinutes.clamped(Settings.timerMinutesRange.lowerBound, Settings.timerMinutesRange.upperBound)
        s.timerFadeMinutes = s.timerFadeMinutes
            .clamped(Settings.timerFadeMinutesRange.lowerBound, Settings.timerFadeMinutesRange.upperBound)
        s.timerFadeMinutes = min(s.timerFadeMinutes, s.timerMinutes)
        return s
    }

    // Editing one end of a range never moves the other end: the edited value stops at the
    // minimum span instead (validated() alone would reorder/swap, which is confusing in a UI).
    public mutating func setMinIntensity(_ v: Double) { minIntensity = v.clamped(0, maxIntensity - Settings.minimumSpan) }
    public mutating func setMaxIntensity(_ v: Double) { maxIntensity = v.clamped(minIntensity + Settings.minimumSpan, 1) }
    public mutating func setWarmestColor(_ v: Double) { warmestColor = v.clamped(0, coolestColor - Settings.minimumSpan) }
    public mutating func setCoolestColor(_ v: Double) { coolestColor = v.clamped(warmestColor + Settings.minimumSpan, 1) }

    /// Orders and clamps a lower/upper pair, enforcing `minimumSpan`. Invalid input falls back
    /// to defaults rather than producing an empty range.
    static func orderedSpan(_ a: Double, _ b: Double, defaults: (Double, Double)) -> (Double, Double) {
        guard a.isFinite, b.isFinite else { return defaults }
        var lo = min(a, b).unitClamped
        var hi = max(a, b).unitClamped
        if hi - lo < minimumSpan {
            if hi + minimumSpan - (hi - lo) <= 1 { hi = lo + minimumSpan } else { lo = hi - minimumSpan }
        }
        return (lo.unitClamped, hi.unitClamped)
    }

    // Lenient decoding: unknown/missing/invalid fields fall back to defaults individually.
    private enum CodingKeys: String, CodingKey {
        case sensitivity, momentum, discreteColor, detentHaptics, warmestColor, coolestColor,
             minIntensity, maxIntensity, meterHoldSeconds, meterOpacity, showNumbers, haptics,
             restoreOnLaunch, keepAwake, timerMinutes, timerFade, timerFadeMinutes, readableMenus
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var s = Settings()
        func d(_ k: CodingKeys) -> Double? { try? c.decodeIfPresent(Double.self, forKey: k) }
        func b(_ k: CodingKeys) -> Bool? { try? c.decodeIfPresent(Bool.self, forKey: k) }
        s.sensitivity = d(.sensitivity) ?? s.sensitivity
        s.momentum = d(.momentum) ?? s.momentum
        s.discreteColor = b(.discreteColor) ?? s.discreteColor
        s.detentHaptics = b(.detentHaptics) ?? s.detentHaptics
        s.warmestColor = d(.warmestColor) ?? s.warmestColor
        s.coolestColor = d(.coolestColor) ?? s.coolestColor
        s.minIntensity = d(.minIntensity) ?? s.minIntensity
        s.maxIntensity = d(.maxIntensity) ?? s.maxIntensity
        s.meterHoldSeconds = d(.meterHoldSeconds) ?? s.meterHoldSeconds
        s.meterOpacity = d(.meterOpacity) ?? s.meterOpacity
        s.showNumbers = b(.showNumbers) ?? s.showNumbers
        s.haptics = b(.haptics) ?? s.haptics
        s.restoreOnLaunch = b(.restoreOnLaunch) ?? s.restoreOnLaunch
        s.keepAwake = b(.keepAwake) ?? s.keepAwake
        s.timerMinutes = d(.timerMinutes) ?? s.timerMinutes
        s.timerFade = b(.timerFade) ?? s.timerFade
        s.timerFadeMinutes = d(.timerFadeMinutes) ?? s.timerFadeMinutes
        s.readableMenus = b(.readableMenus) ?? s.readableMenus
        self = s.validated()
    }
}
