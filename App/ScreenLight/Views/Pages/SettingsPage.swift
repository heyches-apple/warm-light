import ScreenLightCore
import SwiftUI

/// Settings (G21). Ranges are enforced by Settings.validated(); limits clamp the current light.
struct SettingsPage: View {
    @ObservedObject var controller: LightController
    let back: () -> Void
    @Environment(\.safePalette) private var palette
    @State private var confirmReset = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageHeader(title: "Settings", back: back)

            section("Gestures")
            SafeSliderRow(title: "Sensitivity", value: binding(\.sensitivity), range: Settings.sensitivityRange,
                          step: 0.05, format: { String(format: "%.2f×", $0) }, identifier: "settings.sensitivity")
            SafeSliderRow(title: "Momentum", value: binding(\.momentum), range: Settings.momentumRange,
                          step: 0.05, format: { $0 == 0 ? "Off" : "\(Int(($0 * 100).rounded()))%" },
                          identifier: "settings.momentum")
            note("Momentum makes quick swipes travel farther and lets a decisive flick jump to the end.")

            section("Colour")
            SafeToggleRow(title: "Step between colours", footnote: "Discrete colours with a next-step marker",
                          isOn: binding(\.discreteColor), identifier: "settings.discrete")
            SafeSliderRow(title: "Warmest colour", value: rangeBinding(\.warmestColor, { $0.setWarmestColor($1) }), range: 0...1,
                          step: 0.01, format: Self.colorName, identifier: "settings.warmest")
            SafeSliderRow(title: "Coolest colour", value: rangeBinding(\.coolestColor, { $0.setCoolestColor($1) }), range: 0...1,
                          step: 0.01, format: Self.colorName, identifier: "settings.coolest")

            section("Intensity")
            SafeSliderRow(title: "Minimum", value: rangeBinding(\.minIntensity, { $0.setMinIntensity($1) }), range: 0...1, step: 0.01,
                          format: Self.percent, identifier: "settings.minIntensity")
            SafeSliderRow(title: "Maximum", value: rangeBinding(\.maxIntensity, { $0.setMaxIntensity($1) }), range: 0...1, step: 0.01,
                          format: Self.percent, identifier: "settings.maxIntensity")

            section("Meters")
            SafeSliderRow(title: "Show meters for", value: binding(\.meterHoldSeconds), range: Settings.meterHoldRange,
                          step: 0.1, format: { String(format: "%.1f s", $0) }, identifier: "settings.meterHold")
            SafeSliderRow(title: "Meter opacity", value: binding(\.meterOpacity), range: Settings.meterOpacityRange,
                          step: 0.05, format: Self.percent, identifier: "settings.meterOpacity")
            SafeToggleRow(title: "Show numbers", isOn: binding(\.showNumbers), identifier: "settings.numbers")

            section("Behaviour")
            SafeToggleRow(title: "Haptics", isOn: binding(\.haptics), identifier: "settings.haptics")
            SafeToggleRow(title: "Detent haptics", footnote: "A tick when passing a colour landmark",
                          isOn: binding(\.detentHaptics), identifier: "settings.detentHaptics")
            SafeToggleRow(title: "Restore last light on launch", footnote: "Off: start at dim amber",
                          isOn: binding(\.restoreOnLaunch), identifier: "settings.restore")
            SafeToggleRow(title: "Keep screen awake", footnote: "While the light is on",
                          isOn: binding(\.keepAwake), identifier: "settings.keepAwake")
            SafeToggleRow(title: "Readable menus", footnote: "Lets menu text be brighter than a very dim light",
                          isOn: binding(\.readableMenus), identifier: "settings.readableMenus")

            section("Sleep timer")
            note("Default \(Int(controller.settings.timerMinutes)) min" +
                 (controller.settings.timerFade ? ", fading over the last \(String(format: "%g", controller.settings.timerFadeMinutes)) min" : ", no fade") +
                 ". Change these on the Sleep timer page.")

            SafeButton(title: confirmReset ? "Tap again to reset all settings" : "Reset settings to defaults",
                       systemImage: "arrow.counterclockwise", prominent: confirmReset,
                       identifier: "settings.reset") {
                if confirmReset { controller.resetSettings(); confirmReset = false } else { confirmReset = true }
            }
            note("Reset keeps your favorites and current light.")
        }
    }

    static func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
    static func colorName(_ v: Double) -> String { Spectrum.describe(position: v) }

    private func section(_ title: String) -> some View {
        Text(title.uppercased()).font(.caption.weight(.semibold))
            .foregroundStyle(Color(palette.secondaryText))
            .padding(.top, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(Color(palette.secondaryText))
    }

    private func rangeBinding(_ keyPath: KeyPath<Settings, Double>,
                              _ setter: @escaping (inout Settings, Double) -> Void) -> Binding<Double> {
        Binding(get: { controller.settings[keyPath: keyPath] },
                set: { v in controller.updateSettings { setter(&$0, v) } })
    }

    private func binding<T>(_ keyPath: WritableKeyPath<Settings, T>) -> Binding<T> {
        Binding(get: { controller.settings[keyPath: keyPath] },
                set: { v in controller.updateSettings { $0[keyPath: keyPath] = v } })
    }
}
