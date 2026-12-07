import ScreenLightCore
import SwiftUI

/// Rear torch (D-17): a black screen, the same gesture surface as the light (vertical = torch
/// intensity, double tap = on/off, tap = reveal controls, long press = menu; horizontal does
/// nothing). Controls appear only after a touch and fade again.
struct TorchScreen: View {
    @ObservedObject var controller: LightController
    @ObservedObject var tools: ToolController
    @Environment(\.safePalette) private var palette

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea().accessibilityHidden(true)

            TouchSurface(controller: controller)
                .ignoresSafeArea()
                .accessibilityElement()
                .accessibilityLabel("Rear torch")
                .accessibilityIdentifier("torchSurface")
                .accessibilityValue(valueText)
                .accessibilityHint("Swipe up or down to change torch brightness. Use the actions to turn it on or off, inspect, or return to the screen light.")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: tools.accessibilityAdjustTorch(steps: 1)
                    case .decrement: tools.accessibilityAdjustTorch(steps: -1)
                    @unknown default: break
                    }
                }
                .accessibilityAction(named: tools.torchOn ? "Turn torch off" : "Turn torch on") { tools.toggleTorch() }
                .accessibilityAction(named: "Inspect with camera") { controller.enterInspection() }
                .accessibilityAction(named: "Back to screen light") { controller.returnToScreenLight() }
                .accessibilityAction(named: "Open menu") { controller.openMenu() }

            if tools.indicatorsVisible || !tools.torchOn {
                status.allowsHitTesting(false).transition(.opacity)
            }

            if tools.indicatorsVisible, tools.torchOn {
                GeometryReader { geo in
                    ToolLevelMeter(value: tools.prefs.torchIntensity, effective: noticeableEffective,
                                   label: "\(Int((tools.prefs.torchIntensity * 100).rounded()))%")
                        .frame(width: 44, height: max(150, geo.size.height * 0.45))
                        .position(x: geo.size.width - 40, y: geo.size.height / 2)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            if tools.indicatorsVisible {
                VStack {
                    Spacer()
                    HStack(spacing: 28) {
                        ToolButton(systemImage: "lightbulb", label: "Back to screen light",
                                   identifier: "torch.screenLight") { controller.returnToScreenLight() }
                        if tools.inspectionSupported {
                            ToolButton(systemImage: "camera.viewfinder", label: "Inspect with camera",
                                       identifier: "torch.inspect") { controller.enterInspection() }
                        }
                    }
                    .padding(.bottom, 28)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: tools.indicatorsVisible)
    }

    private var noticeableEffective: Double? {
        guard let e = tools.effectiveTorchLevel, let r = tools.requestedTorchLevel,
              TorchPolicy.differsNoticeably(requested: r, effective: e) else { return nil }
        return e
    }

    private var valueText: String {
        guard tools.torchOn else { return "Off" }
        var text = "On, \(Int((tools.prefs.torchIntensity * 100).rounded())) percent"
        if let e = noticeableEffective { text += ", hardware reports \(Int((e * 100).rounded())) percent" }
        if tools.thermal >= .serious { text += ", limited because the device is warm" }
        return text
    }

    private var status: some View {
        VStack(spacing: 6) {
            Image(systemName: tools.torchOn ? "flashlight.on.fill" : "flashlight.off.fill").font(.title2)
            Text(tools.torchOn ? "Torch \(Int((tools.prefs.torchIntensity * 100).rounded()))%" : "Torch off")
                .font(.headline.monospacedDigit())
            if let e = noticeableEffective {
                Text("Hardware reports \(Int((e * 100).rounded()))%").font(.caption)
            }
            if !tools.torchOn {
                Text(tools.torchAvailable ? "Double tap to turn on" : "The torch is unavailable right now")
                    .font(.footnote)
                    .foregroundStyle(Color(palette.secondaryText))
            } else if tools.thermal >= .serious {
                Text("Limited while the device is warm").font(.footnote)
                    .foregroundStyle(Color(palette.secondaryText))
            }
        }
        .foregroundStyle(Color(palette.text))
        .accessibilityHidden(true)
    }
}
