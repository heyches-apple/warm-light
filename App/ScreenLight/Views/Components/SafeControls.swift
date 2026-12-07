import ScreenLightCore
import SwiftUI

// Illumination-safe building blocks (DECISIONS D-06). No system Toggle/Slider/Stepper/alert
// visuals are used: those render white, green or blue. Each control keeps native VoiceOver
// semantics through `accessibilityRepresentation`.

extension Color {
    init(_ rgb: RGB) { self.init(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: 1) }
}

struct PaletteKey: EnvironmentKey {
    static let defaultValue = SafePalette(reference: RGB(hex: 0x802000))
}

extension EnvironmentValues {
    var safePalette: SafePalette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

struct PageHeader: View {
    @Environment(\.safePalette) private var palette
    let title: String
    var back: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            if let back {
                Button(action: back) {
                    Image(systemName: "chevron.left").font(.body.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Back")
                .accessibilityIdentifier("menu.back")
            }
            Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Spacer()
        }
        .foregroundStyle(Color(palette.text))
    }
}

struct PanelRowButton: View {
    @Environment(\.safePalette) private var palette
    let title: String
    let systemImage: String
    var detail: String?
    var identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: systemImage).frame(width: 26)
                Text(title).font(.body)
                Spacer(minLength: 8)
                if let detail { Text(detail).font(.callout.monospacedDigit()).foregroundStyle(Color(palette.secondaryText)) }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .foregroundStyle(Color(palette.text))
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(palette.controlTrack)))
        .accessibilityIdentifier(identifier)
    }
}

struct SafeButton: View {
    @Environment(\.safePalette) private var palette
    let title: String
    var systemImage: String?
    var prominent = false
    var identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title).font(.body.weight(prominent ? .semibold : .regular))
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .foregroundStyle(Color(prominent ? palette.panel : palette.text))
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(prominent ? palette.controlFill : palette.controlTrack)))
        .accessibilityIdentifier(identifier)
    }
}

struct SafeToggleRow: View {
    @Environment(\.safePalette) private var palette
    let title: String
    var footnote: String?
    @Binding var isOn: Bool
    var identifier: String

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body)
                    if let footnote { Text(footnote).font(.caption).foregroundStyle(Color(palette.secondaryText)) }
                }
                Spacer(minLength: 8)
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule().fill(Color(isOn ? palette.controlFill : palette.controlTrack))
                        .overlay(Capsule().stroke(Color(palette.panelBorder), lineWidth: 1))
                    Circle().fill(Color(isOn ? palette.panel : palette.secondaryText)).padding(3)
                }
                .frame(width: 46, height: 28)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .foregroundStyle(Color(palette.text))
        .accessibilityRepresentation { Toggle(title, isOn: $isOn) }
        .accessibilityIdentifier(identifier)
    }
}

struct SafeSliderRow: View {
    @Environment(\.safePalette) private var palette
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 0.01
    let format: (Double) -> String
    var identifier: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.body)
                Spacer()
                Text(format(value)).font(.callout.monospacedDigit()).foregroundStyle(Color(palette.secondaryText))
            }
            GeometryReader { geo in
                let fraction = ((value - range.lowerBound) / (range.upperBound - range.lowerBound)).unitClamped
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(palette.controlTrack)).frame(height: 6)
                    Capsule().fill(Color(palette.controlFill)).frame(width: max(6, geo.size.width * fraction), height: 6)
                    Circle().fill(Color(palette.text)).frame(width: 22, height: 22)
                        .offset(x: (geo.size.width - 22) * fraction)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                // Minimum distance + horizontal intent: a finger landing here to scroll the page
                // never changes the value (an accidental "Minimum" change could brighten the light).
                .gesture(DragGesture(minimumDistance: 8).onChanged { g in
                    guard abs(g.translation.width) > abs(g.translation.height) else { return }
                    let f = (g.location.x / max(geo.size.width, 1)).unitClamped
                    set(range.lowerBound + f * (range.upperBound - range.lowerBound))
                })
            }
            .frame(height: 32)
        }
        .foregroundStyle(Color(palette.text))
        .accessibilityRepresentation {
            Slider(value: Binding(get: { value }, set: { set($0) }), in: range, step: step) { Text(title) }
                .accessibilityValue(format(value))
        }
        .accessibilityIdentifier(identifier)
    }

    private func set(_ raw: Double) {
        let stepped = step > 0 ? (raw / step).rounded() * step : raw
        value = stepped.clamped(range.lowerBound, range.upperBound)
    }
}

/// Spectrum position shown without emitting the spectrum: a track with landmark ticks and a
/// marker, all in the current palette (used for favorite previews and the colour meter).
struct SpectrumPositionBar: View {
    @Environment(\.safePalette) private var palette
    let position: Double
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(palette.controlTrack)).frame(height: height)
                ForEach(Spectrum.landmarks) { l in
                    Rectangle().fill(Color(palette.secondaryText)).frame(width: 1, height: height * 2.5)
                        .offset(x: geo.size.width * l.position - 0.5)
                }
                Circle().fill(Color(palette.text)).frame(width: height * 3, height: height * 3)
                    .offset(x: (geo.size.width - height * 3) * position)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: height * 3)
        .accessibilityHidden(true)
    }
}

extension View {
    /// `scrollBounceBehavior(.basedOnSize)` where available (iOS 16.4+); plain bounce before.
    @ViewBuilder
    func bounceOnlyWhenScrollable() -> some View {
        if #available(iOS 16.4, *) {
            scrollBounceBehavior(.basedOnSize)
        } else {
            self
        }
    }
}
