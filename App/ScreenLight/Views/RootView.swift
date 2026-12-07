import ScreenLightCore
import SwiftUI

/// Top of the view tree. Picks the surface for the current mode (always Screen Light at launch,
/// D-16) and hosts what every mode shares: the hidden menu, transient notices and the global
/// presentation rules (no status bar, deferred system gestures, dark style, safe palette).
struct RootView: View {
    @ObservedObject var controller: LightController
    @ObservedObject var tools: ToolController
    let services: ToolServices
    let onWindowAvailable: (UIWindow) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let palette = controller.palette
        ZStack {
            switch tools.mode {
            case .screenLight:
                LightScreen(controller: controller, onWindowAvailable: onWindowAvailable)
            case .torch:
                TorchScreen(controller: controller, tools: tools)
                    .transition(.opacity)
            case .inspection:
                InspectionScreen(controller: controller, tools: tools, services: services)
                    .transition(.opacity)
            }

            if let notice = tools.notice, !controller.isMenuOpen {
                NoticeView(text: notice.text)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            if controller.isMenuOpen {
                MenuOverlay(controller: controller, tools: tools)
                    .transition(.opacity)
            }
        }
        .environment(\.safePalette, palette)
        .tint(Color(palette.text))               // caret, selection, focus: never system blue
        // Opacity-only transitions: blending a darker layer over the light can never brighten it.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: controller.metersVisible)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: controller.isMenuOpen)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: controller.lockHintVisible)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: tools.mode)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: tools.notice)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
        .preferredColorScheme(.dark)
    }
}

/// Native services the tool views need directly (preview layer, images, share files).
@MainActor
struct ToolServices {
    let capture: CaptureService?
    let media: MediaStore?
}

/// Transient message near the top, drawn on a black scrim with the safe palette.
struct NoticeView: View {
    @Environment(\.safePalette) private var palette
    let text: String

    var body: some View {
        VStack {
            Text(text)
                .font(.callout.weight(.medium))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color(palette.text))
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.75)))
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .accessibilityAddTraits(.updatesFrequently)
            Spacer()
        }
        .onAppear { UIAccessibility.post(notification: .announcement, argument: text) }
    }
}

/// Accessible routes into the tools from the screen-light surface (S10).
struct ToolEntryActions: ViewModifier {
    @ObservedObject var controller: LightController

    func body(content: Content) -> some View {
        content
            .accessibilityAction(named: "Rear torch") {
                if controller.tools.torchSupported { controller.enterTorch() }
            }
            .accessibilityAction(named: "Inspect with camera") {
                if controller.tools.inspectionSupported { controller.enterInspection() }
            }
    }
}
