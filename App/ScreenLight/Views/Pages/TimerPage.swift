import ScreenLightCore
import SwiftUI

/// Sleep timer (G14). Duration and fade are Settings fields (single source of truth); the running
/// timer lives in the controller and is never persisted.
struct TimerPage: View {
    @ObservedObject var controller: LightController
    let back: () -> Void
    @Environment(\.safePalette) private var palette

    private static let presets: [Double] = [5, 10, 15, 30, 45, 60, 90, 120]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageHeader(title: "Sleep timer", back: back)
            if controller.timer != nil {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(LightController.formatRemaining(controller.timerRemaining ?? 0))
                            .font(.system(.largeTitle, design: .rounded).monospacedDigit().weight(.semibold))
                            .accessibilityLabel("Remaining \(LightController.formatRemaining(controller.timerRemaining ?? 0))")
                            .accessibilityIdentifier("timer.remaining")
                        Text(fadeStatus).font(.callout).foregroundStyle(Color(palette.secondaryText))
                    }
                }
                SafeButton(title: "Cancel timer", systemImage: "xmark", identifier: "timer.cancel") {
                    controller.cancelTimer()
                }
            } else {
                Text("Duration").font(.callout).foregroundStyle(Color(palette.secondaryText))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 8) {
                    ForEach(Self.presets, id: \.self) { m in
                        let selected = controller.settings.timerMinutes == m
                        Button { controller.updateSettings { $0.timerMinutes = m } } label: {
                            Text("\(Int(m)) min").font(.callout.monospacedDigit())
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .foregroundStyle(Color(selected ? palette.panel : palette.text))
                        .background(RoundedRectangle(cornerRadius: 10)
                            .fill(Color(selected ? palette.controlFill : palette.controlTrack)))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("timer.preset.\(Int(m))")
                    }
                }
                SafeSliderRow(title: "Custom duration",
                              value: binding(\.timerMinutes), range: Settings.timerMinutesRange, step: 1,
                              format: { "\(Int($0)) min" }, identifier: "timer.duration")
                SafeToggleRow(title: "Fade out gradually", footnote: "Dims smoothly before turning off",
                              isOn: binding(\.timerFade), identifier: "timer.fade")
                if controller.settings.timerFade {
                    SafeSliderRow(title: "Fade over the last",
                                  value: binding(\.timerFadeMinutes),
                                  range: Settings.timerFadeMinutesRange.lowerBound...max(Settings.timerFadeMinutesRange.lowerBound + 0.5, min(Settings.timerFadeMinutesRange.upperBound, controller.settings.timerMinutes)),
                                  step: 0.5,
                                  format: { $0 < 1 ? "\(Int($0 * 60)) s" : String(format: "%g min", $0) },
                                  identifier: "timer.fadeMinutes")
                }
                SafeButton(title: "Start \(Int(controller.settings.timerMinutes))-minute timer", systemImage: "timer",
                           prominent: true, identifier: "timer.start") {
                    controller.startTimer()
                }
                Text("When the timer ends the light turns off and the screen can sleep normally.")
                    .font(.caption).foregroundStyle(Color(palette.secondaryText))
            }
        }
    }

    private var fadeStatus: String {
        guard let t = controller.timer else { return "" }
        if t.fadeDuration == 0 { return "Turns off when the timer ends" }
        return controller.fadeFactor < 1 ? "Fading out" : "Fades out over the last \(LightController.formatRemaining(t.fadeDuration))"
    }

    private func binding<T>(_ keyPath: WritableKeyPath<Settings, T>) -> Binding<T> {
        Binding(get: { controller.settings[keyPath: keyPath] },
                set: { v in controller.updateSettings { $0[keyPath: keyPath] = v } })
    }
}
