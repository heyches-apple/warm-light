import ScreenLightCore
import SwiftUI

/// Transient axis-aligned meters: vertical = intensity (matches the vertical gesture), horizontal
/// = colour (matches the horizontal gesture). Drawn darker than the light on the light itself;
/// the colour meter conveys the spectrum by position and labels, never by cooler pixels.
struct MeterOverlay: View {
    @ObservedObject var controller: LightController
    @Environment(\.safePalette) private var palette

    var body: some View {
        GeometryReader { geo in
            let s = controller.settings
            ZStack {
                IntensityMeter(intensity: controller.level.intensity,
                               minLimit: s.minIntensity, maxLimit: s.maxIntensity,
                               showNumbers: s.showNumbers)
                    .frame(width: 64, height: max(160, geo.size.height * 0.5))
                    .position(x: geo.size.width - 44, y: geo.size.height / 2)

                ColorMeter(position: controller.level.colorPosition,
                           discrete: s.discreteColor,
                           direction: controller.lastColorDirection,
                           warmest: s.warmestColor, coolest: s.coolestColor,
                           showNumbers: s.showNumbers)
                    .frame(width: min(geo.size.width * 0.78, 520), height: 64)
                    .position(x: geo.size.width / 2, y: geo.size.height - 56)
            }
            .opacity(s.meterOpacity)
        }
        .accessibilityHidden(true)     // values are exposed on the light surface element
    }
}

struct IntensityMeter: View {
    @Environment(\.safePalette) private var palette
    let intensity: Double
    let minLimit: Double
    let maxLimit: Double
    let showNumbers: Bool

    var body: some View {
        HStack(spacing: 8) {
            if showNumbers {
                Text("\(Int((intensity * 100).rounded()))%")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .frame(width: 40, alignment: .trailing)
            }
            GeometryReader { geo in
                let h = geo.size.height
                ZStack(alignment: .bottom) {
                    Capsule().stroke(Color(palette.markOnLight), lineWidth: 1.5)
                    Capsule().fill(Color(palette.markOnLight)).frame(height: max(6, h * intensity))
                    // Landmarks at 25/50/75%.
                    ForEach([0.25, 0.5, 0.75], id: \.self) { m in
                        Rectangle().fill(Color(palette.markOnLightStrong)).frame(width: 14, height: 1)
                            .offset(y: -h * m)
                    }
                    // Configured limits.
                    if minLimit > 0 { limitMark.offset(y: -h * minLimit) }
                    if maxLimit < 1 { limitMark.offset(y: -h * maxLimit) }
                    // Exact position.
                    Capsule().fill(Color(palette.markOnLightStrong)).frame(width: 18, height: 4)
                        .offset(y: -h * intensity + 2)
                }
            }
            .frame(width: 10)
        }
        .foregroundStyle(Color(palette.markOnLightStrong))
    }

    private var limitMark: some View {
        Rectangle().fill(Color(palette.markOnLightStrong)).frame(width: 20, height: 2)
    }
}

struct ColorMeter: View {
    @Environment(\.safePalette) private var palette
    let position: Double
    let discrete: Bool
    let direction: Int
    let warmest: Double
    let coolest: Double
    let showNumbers: Bool

    var body: some View {
        VStack(spacing: 6) {
            if showNumbers { label.font(.caption.weight(.semibold)) }
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().stroke(Color(palette.markOnLight), lineWidth: 1.5).frame(height: 10)
                    ForEach(Spectrum.landmarks) { l in
                        Rectangle().fill(Color(palette.markOnLightStrong))
                            .frame(width: 1.5, height: 16)
                            .offset(x: w * l.position - 0.75)
                    }
                    if discrete, let next = Spectrum.nextThreshold(from: position, direction: direction) {
                        // Explicit next threshold: a taller dashed mark.
                        Rectangle().stroke(Color(palette.markOnLightStrong), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                            .frame(width: 1.5, height: 26)
                            .offset(x: w * next - 0.75)
                    }
                    if warmest > 0 { endpointMark.offset(x: w * warmest - 1) }
                    if coolest < 1 { endpointMark.offset(x: w * coolest - 1) }
                    Capsule().fill(Color(palette.markOnLightStrong))
                        .frame(width: 5, height: 24)
                        .offset(x: w * position - 2.5)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 28)
            HStack {
                Text("Red")
                Spacer()
                Text("White")
            }
            .font(.caption2)
        }
        .foregroundStyle(Color(palette.markOnLightStrong))
    }

    private var endpointMark: some View {
        Rectangle().fill(Color(palette.markOnLightStrong)).frame(width: 2, height: 22)
    }

    private var label: Text {
        let name = discrete ? Spectrum.nearestLandmark(to: position).name : Spectrum.describe(position: position)
        let pct = Int((position * 100).rounded())
        if discrete, let next = Spectrum.nextThreshold(from: position, direction: direction) {
            let target = Spectrum.nearestLandmark(to: next + (direction >= 0 ? 0.001 : -0.001)).name
            let distance = Int((abs(next - position) * 100).rounded())
            return Text("\(name) · \(pct) — \(target) in \(distance)")
        }
        return Text("\(name) · \(pct)")
    }
}
