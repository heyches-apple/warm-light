import ScreenLightCore
import SwiftUI

/// The whole app surface: the light, the native touch layer, transient meters, the lock hint
/// and the hidden menu. No persistent controls (PRODUCT "Core interaction").
struct LightScreen: View {
    @ObservedObject var controller: LightController
    let onWindowAvailable: (UIWindow) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let palette = controller.palette
        ZStack {
            Color(controller.renderColor)
                .ignoresSafeArea()
                .accessibilityHidden(true)

            TouchSurface(controller: controller, onWindowAvailable: onWindowAvailable)
                .ignoresSafeArea()
                .modifier(LightAccessibility(controller: controller))

            if controller.metersVisible && controller.isOn {
                MeterOverlay(controller: controller)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            if controller.lockHintVisible && controller.isOn && !controller.isMenuOpen {
                LockHint(locked: controller.isLocked)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            if controller.isMenuOpen {
                MenuOverlay(controller: controller)
                    .transition(.opacity)
            }
        }
        .environment(\.safePalette, palette)
        .tint(Color(palette.text))               // caret, selection, focus: never system blue
        // Opacity-only transitions: blending a darker layer over the light can never brighten it.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: controller.metersVisible)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: controller.isMenuOpen)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: controller.lockHintVisible)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
        .preferredColorScheme(.dark)
    }
}

/// VoiceOver / Switch Control / Voice Control equivalents for every gesture (G22).
struct LightAccessibility: ViewModifier {
    @ObservedObject var controller: LightController

    func body(content: Content) -> some View {
        content
            .accessibilityElement()
            .accessibilityLabel("Screen light")
            .accessibilityIdentifier("lightSurface")
            .accessibilityValue(controller.accessibilityValueDescription)
            .accessibilityHint(controller.isLocked
                ? "Locked. Use the Unlock action."
                : "Swipe up or down to change intensity. Actions change colour, turn off, lock or open the menu.")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: controller.accessibilityAdjustIntensity(steps: 1)
                case .decrement: controller.accessibilityAdjustIntensity(steps: -1)
                @unknown default: break
                }
            }
            .accessibilityAction(named: "Warmer") { controller.accessibilityStepColor(direction: -1) }
            .accessibilityAction(named: "Cooler") { controller.accessibilityStepColor(direction: 1) }
            .accessibilityAction(named: controller.isOn ? "Turn off" : "Turn on") { controller.toggleOn() }
            .accessibilityAction(named: controller.isLocked ? "Unlock" : "Lock") { controller.toggleLock() }
            .accessibilityAction(named: "Open menu") { controller.openMenu() }
            .accessibilityAction { controller.openMenu() }     // default activate = menu
    }
}

struct LockHint: View {
    @Environment(\.safePalette) private var palette
    let locked: Bool

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: locked ? "lock.fill" : "lock.open.fill").font(.title2)
            Text(locked ? "Locked — press and hold to unlock" : "Unlocked").font(.footnote.weight(.medium))
        }
        .foregroundStyle(Color(palette.markOnLightStrong))
        .padding(.horizontal, 16).padding(.vertical, 12)
        .accessibilityHidden(true)
    }
}
