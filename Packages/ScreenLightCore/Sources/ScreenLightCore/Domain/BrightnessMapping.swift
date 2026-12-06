import Foundation

/// Calibration constants for perceptual intensity → hardware + pixel output (DECISIONS D-05).
/// All values are engineering starting points, NOT measured laws; tune on physical devices.
public struct BrightnessCalibration: Equatable, Sendable {
    /// Exponent of the perceptual control curve (package candidate 2.7).
    public var gamma: Double = 2.7
    /// Relative output luminance at intensity 0 (the dimmest "on" light). Must be > 0 so that
    /// minimum is distinct from off.
    public var luminanceFloor: Double = 0.0015
    /// Assumed relative luminance at hardware brightness 0 vs 1. Below this output level the
    /// hardware stays at 0 and pixel attenuation carries the rest. Device-dependent.
    public var hardwareFloorLuminance: Double = 0.06
    /// Assumed hardware response exponent: luminance(h) = floor + (1 - floor) * h^k.
    public var hardwareExponent: Double = 1.0

    public init() {}

    public static let standard = BrightnessCalibration()
}

/// What the display layer must do for the current light.
public struct DisplayOutput: Equatable, Sendable {
    /// Requested `UIScreen.brightness`, 0...1.
    public var hardwareBrightness: Double
    /// Linear-light multiplier applied to the selected colour's pixels, 0...1.
    public var pixelScale: Double
    /// Colour to paint, gamma-encoded sRGB (selected colour × pixelScale).
    public var color: RGB
    public var isOff: Bool

    public static let off = DisplayOutput(hardwareBrightness: 0, pixelScale: 0, color: .black, isOff: true)
}

public enum BrightnessMapping {
    /// Perceptual control (0...1) → relative output luminance (floor...1). Strictly increasing.
    public static func luminance(forIntensity intensity: Double, calibration c: BrightnessCalibration = .standard) -> Double {
        let i = intensity.unitClamped
        return c.luminanceFloor + (1 - c.luminanceFloor) * pow(i, c.gamma)
    }

    /// Splits a relative luminance into hardware brightness and pixel attenuation.
    /// Both components are continuous across the crossover (hardware 0 ↔ pixel 1), so there is
    /// no jump where one mechanism hands over to the other.
    public static func split(luminance: Double, calibration c: BrightnessCalibration = .standard) -> (hardware: Double, pixel: Double) {
        let l = luminance.unitClamped
        let x = c.hardwareFloorLuminance.clamped(1e-6, 0.999)
        if l >= x {
            let normalized = (l - x) / (1 - x)
            return (pow(normalized, 1 / c.hardwareExponent).unitClamped, 1)
        }
        return (0, (l / x).unitClamped)
    }

    public static func output(intensity: Double, color: RGB, calibration c: BrightnessCalibration = .standard) -> DisplayOutput {
        let (hardware, pixel) = split(luminance: luminance(forIntensity: intensity, calibration: c), calibration: c)
        return DisplayOutput(hardwareBrightness: hardware, pixelScale: pixel, color: color.scaledLight(pixel), isOff: false)
    }
}
