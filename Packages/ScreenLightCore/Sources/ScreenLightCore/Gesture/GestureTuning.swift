import Foundation

/// Every gesture constant in one place (DECISIONS D-07). Starting values from the package's
/// proposed tuning; final values must be calibrated with real hands on devices (ACCEPTANCE G24).
public struct GestureTuning: Equatable, Sendable {
    /// Points of travel before a press becomes a drag. Also the tap/long-press movement tolerance.
    public var deadZone: Double = 8
    /// |major| / |minor| displacement ratio at dead-zone exit that locks to one axis.
    public var axisDominance: Double = 1.5
    /// Max interval from the previous tap's release to the next touch-down for a double tap.
    public var doubleTapInterval: Double = 0.30
    /// Max distance between taps of a double tap, in points.
    public var doubleTapMaxDistance: Double = 44
    public var longPressDuration: Double = 0.60
    /// Deliberate hold required to unlock (longer than the menu long press).
    public var unlockLongPressDuration: Double = 1.0
    /// Fraction of the full range covered by dragging across one full screen dimension at
    /// slow speed with sensitivity 1.
    public var baseGain: Double = 1.0
    /// Finger speeds (points / second) between which acceleration ramps in. Physical speed,
    /// not screen fractions, so vertical and horizontal feel the same on tall screens.
    public var accelerationLowSpeed: Double = 300
    public var accelerationHighSpeed: Double = 1500
    /// Gain multiplier at/above `accelerationHighSpeed` with momentum 1.
    public var maxAcceleration: Double = 3.0
    /// Release speed (points / second) along an axis that counts as a decisive flick.
    public var flickSpeed: Double = 1000
    /// Minimum travel (points) along the axis after dead-zone exit for a flick.
    public var flickMinTravel: Double = 30
    /// Velocity estimation window. Long enough to span several 60/120 Hz samples.
    public var velocityWindow: Double = 0.08
    /// If the finger rested this long before lifting, release velocity is treated as zero.
    public var releaseStaleness: Double = 0.07

    public init() {}

    public static let standard = GestureTuning()
}
