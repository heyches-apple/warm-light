import Foundation

/// A user-selected light: perceptual intensity and colour position, both normalised 0...1.
/// This is the persisted "what the user chose" value. Effective output (fade, off, limits)
/// is derived from it and never written back (see LightController.effectiveOutput).
public struct LightLevel: Equatable, Hashable, Sendable, Codable {
    public var intensity: Double
    public var colorPosition: Double

    public init(intensity: Double, colorPosition: Double) {
        self.intensity = intensity.unitClamped
        self.colorPosition = colorPosition.unitClamped
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let i = (try? c.decode(Double.self, forKey: .intensity)) ?? LightLevel.firstLaunch.intensity
        let p = (try? c.decode(Double.self, forKey: .colorPosition)) ?? LightLevel.firstLaunch.colorPosition
        self.init(intensity: i, colorPosition: p)
    }

    /// Conservative warm, dim first-launch default: amber at 20% perceptual intensity.
    public static let firstLaunch = LightLevel(intensity: 0.20, colorPosition: Spectrum.landmark(id: "amber")!.position)

    /// Returns the level constrained to the user's configured limits.
    public func clamped(to settings: Settings) -> LightLevel {
        LightLevel(intensity: intensity.clamped(settings.minIntensity, settings.maxIntensity),
                   colorPosition: colorPosition.clamped(settings.warmestColor, settings.coolestColor))
    }

    public var intensityPercent: Int { Int((intensity * 100).rounded()) }
}
