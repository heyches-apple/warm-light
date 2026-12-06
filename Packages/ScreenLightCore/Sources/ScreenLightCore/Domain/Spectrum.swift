import Foundation

/// A named point on the warm→neutral colour path.
public struct SpectrumLandmark: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    /// Normalised colour position, 0 = deep red, 1 = neutral white.
    public let position: Double
    public let color: RGB
}

/// The single colour path of the light (DECISIONS D-04).
///
/// Piecewise interpolation in gamma-encoded sRGB between landmarks. Every landmark's G and B
/// channels are non-decreasing and R is constant at full, so every channel — and therefore
/// emitted luminance — is monotonic along the path. Landmark positions allocate ~58% of the
/// range to the red→candle end where users need resolution. Hex values are the package's
/// illustrative landmarks; they are not calibrated colour temperatures and no Kelvin is shown.
public enum Spectrum {
    public static let landmarks: [SpectrumLandmark] = [
        SpectrumLandmark(id: "red", name: "Red", position: 0.00, color: RGB(hex: 0xFF0000)),
        SpectrumLandmark(id: "redOrange", name: "Red-orange", position: 0.16, color: RGB(hex: 0xFF3600)),
        SpectrumLandmark(id: "amber", name: "Amber", position: 0.36, color: RGB(hex: 0xFF8500)),
        SpectrumLandmark(id: "candle", name: "Candle", position: 0.58, color: RGB(hex: 0xFFC16A)),
        SpectrumLandmark(id: "warmWhite", name: "Warm white", position: 0.80, color: RGB(hex: 0xFFE1B8)),
        SpectrumLandmark(id: "white", name: "Neutral white", position: 1.00, color: RGB(hex: 0xFFFFFF))
    ]

    public static func landmark(id: String) -> SpectrumLandmark? {
        landmarks.first { $0.id == id }
    }

    /// Continuous colour at `position` (clamped to 0...1). Endpoints are exact.
    public static func color(at position: Double) -> RGB {
        let p = position.unitClamped
        guard let upperIndex = landmarks.firstIndex(where: { $0.position >= p }) else {
            return landmarks[landmarks.count - 1].color
        }
        if upperIndex == 0 { return landmarks[0].color }
        let lo = landmarks[upperIndex - 1]
        let hi = landmarks[upperIndex]
        let t = (p - lo.position) / (hi.position - lo.position)
        return RGB(r: lo.color.r + (hi.color.r - lo.color.r) * t,
                   g: lo.color.g + (hi.color.g - lo.color.g) * t,
                   b: lo.color.b + (hi.color.b - lo.color.b) * t)
    }

    /// Discrete-mode thresholds: midpoints between adjacent landmarks.
    public static var thresholds: [Double] {
        zip(landmarks, landmarks.dropFirst()).map { ($0.position + $1.position) / 2 }
    }

    /// Landmark bucket used by discrete colour mode.
    public static func discreteIndex(for position: Double) -> Int {
        let p = position.unitClamped
        return thresholds.firstIndex(where: { p < $0 }) ?? (landmarks.count - 1)
    }

    public static func nearestLandmark(to position: Double) -> SpectrumLandmark {
        landmarks[discreteIndex(for: position)]
    }

    /// Next discrete threshold in the direction of travel (+1 cooler, -1 warmer), if any.
    public static func nextThreshold(from position: Double, direction: Int) -> Double? {
        let p = position.unitClamped
        return direction >= 0 ? thresholds.first(where: { $0 > p }) : thresholds.last(where: { $0 < p })
    }

    /// Next landmark position strictly beyond `position` in `direction` (for accessible stepping).
    public static func nextLandmarkPosition(from position: Double, direction: Int) -> Double? {
        let p = position.unitClamped
        let eps = 1e-6
        return direction >= 0
            ? landmarks.first(where: { $0.position > p + eps })?.position
            : landmarks.last(where: { $0.position < p - eps })?.position
    }

    /// Colour actually emitted for a position under the current colour mode.
    public static func emittedColor(at position: Double, discrete: Bool) -> RGB {
        discrete ? nearestLandmark(to: position).color : color(at: position)
    }

    /// Human-readable description, e.g. "Amber" or "Between amber and candle".
    public static func describe(position: Double) -> String {
        let p = position.unitClamped
        if let exact = landmarks.first(where: { abs($0.position - p) < 0.02 }) { return exact.name }
        let near = nearestLandmark(to: p)
        return "Near \(near.name.lowercased())"
    }
}
