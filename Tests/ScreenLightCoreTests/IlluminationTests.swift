import Testing
@testable import ScreenLightCore

@Suite("Spectrum (G10)")
struct SpectrumTests {
    @Test func endpointsAreExactRedAndWhite() {
        #expect(Spectrum.color(at: 0) == RGB(hex: 0xFF0000))
        #expect(Spectrum.color(at: 1) == RGB(hex: 0xFFFFFF))
        #expect(Spectrum.color(at: -5) == RGB(hex: 0xFF0000))
        #expect(Spectrum.color(at: .nan) == RGB(hex: 0xFF0000))
        #expect(Spectrum.color(at: 7) == RGB(hex: 0xFFFFFF))
    }

    @Test func landmarksAreExactAtTheirPositions() {
        for l in Spectrum.landmarks { #expect(Spectrum.color(at: l.position) == l.color, "\(l.id)") }
    }

    @Test func everyChannelAndLuminanceIsMonotonic() {
        var prev = Spectrum.color(at: 0)
        for i in 1...1000 {
            let c = Spectrum.color(at: Double(i) / 1000)
            #expect(c.r >= prev.r - 1e-12 && c.g >= prev.g - 1e-12 && c.b >= prev.b - 1e-12)
            #expect(c.relativeLuminance >= prev.relativeLuminance - 1e-12)
            prev = c
        }
    }

    @Test func intermediatesAreSmooth() {
        // No step larger than 2% per channel per 0.5% of travel.
        for i in 0..<200 {
            let a = Spectrum.color(at: Double(i) / 200), b = Spectrum.color(at: Double(i + 1) / 200)
            #expect(abs(a.g - b.g) < 0.02 && abs(a.b - b.b) < 0.02)
        }
    }

    @Test func warmEndGetsMoreThanHalfTheRange() {
        #expect(Spectrum.landmark(id: "candle")!.position > 0.5)
    }

    @Test func discreteModeUsesLandmarksAndReportsNextThreshold() {
        #expect(Spectrum.emittedColor(at: 0.30, discrete: true) == Spectrum.landmark(id: "amber")!.color)
        #expect(Spectrum.emittedColor(at: 0.30, discrete: false) != Spectrum.landmark(id: "amber")!.color)
        let next = Spectrum.nextThreshold(from: 0.30, direction: 1)!
        #expect(abs(next - 0.47) < 1e-9)              // midpoint of amber(0.36) and candle(0.58)
        #expect(Spectrum.nextThreshold(from: 0.30, direction: -1)! < 0.30)
        #expect(Spectrum.nextThreshold(from: 1, direction: 1) == nil)
    }

    @Test func continuousModeHasNoForcedJumps() {
        // In continuous mode a tiny position change produces a tiny colour change everywhere,
        // including across discrete thresholds.
        for th in Spectrum.thresholds {
            let a = Spectrum.emittedColor(at: th - 0.001, discrete: false)
            let b = Spectrum.emittedColor(at: th + 0.001, discrete: false)
            #expect(abs(a.g - b.g) < 0.01 && abs(a.b - b.b) < 0.01)
        }
    }
}

@Suite("Brightness mapping (G11)")
struct BrightnessMappingTests {
    @Test func luminanceIsStrictlyIncreasingFromPositiveFloor() {
        var prev = -1.0
        for i in 0...1000 {
            let l = BrightnessMapping.luminance(forIntensity: Double(i) / 1000)
            #expect(l > prev)
            prev = l
        }
        #expect(BrightnessMapping.luminance(forIntensity: 0) > 0)       // minimum ≠ off
        #expect(abs(BrightnessMapping.luminance(forIntensity: 1) - 1) < 1e-12)
    }

    @Test func lowEndHasFineResolution() {
        // The bottom 20% of travel covers well under 2% of output: fine control when dim.
        #expect(BrightnessMapping.luminance(forIntensity: 0.2) < 0.02)
    }

    @Test func crossoverIsContinuous() {
        let c = BrightnessCalibration.standard
        let x = c.hardwareFloorLuminance
        let below = BrightnessMapping.split(luminance: x - 1e-7)
        let above = BrightnessMapping.split(luminance: x + 1e-7)
        #expect(abs(below.hardware - above.hardware) < 1e-5)
        #expect(abs(below.pixel - above.pixel) < 1e-5)
    }

    @Test func hardwareAndPixelAreMonotonicAcrossRange() {
        var prev = BrightnessMapping.output(intensity: 0, color: .white)
        for i in 1...2000 {
            let o = BrightnessMapping.output(intensity: Double(i) / 2000, color: .white)
            #expect(o.hardwareBrightness >= prev.hardwareBrightness)
            #expect(o.pixelScale >= prev.pixelScale)
            prev = o
        }
    }

    @Test func offIsDistinctFromMinimum() {
        let min = BrightnessMapping.output(intensity: 0, color: Spectrum.color(at: 0))
        #expect(DisplayOutput.off.color == .black)
        #expect(DisplayOutput.off.hardwareBrightness == 0)
        #expect(min.color != .black)
        #expect(!min.isOff)
    }

    @Test func nonFiniteInputsNeverEscape() {
        let o = BrightnessMapping.output(intensity: .nan, color: .white)
        #expect(o.hardwareBrightness.isFinite && o.pixelScale.isFinite)
    }
}

@Suite("Illumination-safe palette (G12 automated part)")
struct SafePaletteTests {
    static let references: [RGB] = stride(from: 0.0, through: 1.0, by: 0.1).flatMap { pos in
        [0.0, 0.02, 0.2, 1.0].map { BrightnessMapping.output(intensity: $0, color: Spectrum.color(at: pos)).color }
    }

    @Test func noColorIsBrighterOrCoolerThanTheLight() {
        for ref in Self.references {
            let p = SafePalette(reference: ref)
            for c in p.allColors {
                #expect(c.isNoBrighterPerChannel(than: ref, tolerance: 1.0 / 512), "\(c.hexString) vs \(ref.hexString)")
                // Not cooler: blue never exceeds the light's blue, and no blue appears on red light.
                if ref.b == 0 { #expect(c.b == 0) }
            }
        }
    }

    @Test func meterMarksAreDarkerThanTheLight() {
        let ref = Spectrum.color(at: 0.36)
        let p = SafePalette(reference: ref)
        #expect(p.markOnLight.relativeLuminance < ref.relativeLuminance)
    }

    @Test func readableMenusIsOptInAndKeepsHue() {
        let hue = Spectrum.color(at: 0)
        let dim = BrightnessMapping.output(intensity: 0, color: hue).color
        let normal = SafePalette(reference: dim)
        let readable = SafePalette(reference: dim, readableMenus: true, hue: hue)
        #expect(normal.text == dim)
        #expect(readable.text.relativeLuminance > dim.relativeLuminance)
        #expect(readable.text.g == 0 && readable.text.b == 0)    // still pure red, not cooler
    }
}
