import Foundation

extension Double {
    /// Clamps to `lo...hi`. Non-finite values (NaN, ±∞) collapse to `lo` so no invalid value
    /// can ever reach the display or persistence layers.
    @inlinable
    public func clamped(_ lo: Double, _ hi: Double) -> Double {
        guard isFinite else { return lo }
        return Swift.min(Swift.max(self, lo), hi)
    }

    @inlinable
    public var unitClamped: Double { clamped(0, 1) }
}

/// Gamma-encoded sRGB colour with channels in 0...1.
public struct RGB: Equatable, Hashable, Sendable, Codable {
    public var r: Double
    public var g: Double
    public var b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = r.unitClamped
        self.g = g.unitClamped
        self.b = b.unitClamped
    }

    public init(hex: UInt32) {
        self.init(r: Double((hex >> 16) & 0xFF) / 255,
                  g: Double((hex >> 8) & 0xFF) / 255,
                  b: Double(hex & 0xFF) / 255)
    }

    public static let black = RGB(r: 0, g: 0, b: 0)
    public static let white = RGB(r: 1, g: 1, b: 1)

    /// sRGB electro-optical transfer: encoded → linear light.
    @inlinable
    public static func toLinear(_ v: Double) -> Double {
        v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }

    /// Linear light → encoded sRGB.
    @inlinable
    public static func toEncoded(_ v: Double) -> Double {
        let v = v.unitClamped
        return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
    }

    /// Scales emitted light by `factor` (0...1) in linear light. Hue/chromaticity is preserved
    /// and no channel can increase, so a scaled colour is never brighter or cooler than `self`.
    public func scaledLight(_ factor: Double) -> RGB {
        let k = factor.unitClamped
        return RGB(r: RGB.toEncoded(RGB.toLinear(r) * k),
                   g: RGB.toEncoded(RGB.toLinear(g) * k),
                   b: RGB.toEncoded(RGB.toLinear(b) * k))
    }

    /// WCAG relative luminance (linear, 0...1).
    public var relativeLuminance: Double {
        0.2126 * RGB.toLinear(r) + 0.7152 * RGB.toLinear(g) + 0.0722 * RGB.toLinear(b)
    }

    /// True when no channel of `self` exceeds the matching channel of `other` (with tolerance).
    public func isNoBrighterPerChannel(than other: RGB, tolerance: Double = 1e-9) -> Bool {
        r <= other.r + tolerance && g <= other.g + tolerance && b <= other.b + tolerance
    }

    public var hexString: String {
        String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }
}
