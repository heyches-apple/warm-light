import ScreenLightCore
import SwiftUI

enum MenuPage: Hashable { case root, favorites, timer, settings, about }

/// Hidden menu revealed by long press. A darkening scrim (tap to dismiss) plus a tinted panel;
/// every page draws only with the SafePalette. No system sheets, alerts or navigation bars.
struct MenuOverlay: View {
    @ObservedObject var controller: LightController
    @ObservedObject var tools: ToolController
    @Environment(\.safePalette) private var palette
    @State private var page: MenuPage = .root

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { controller.closeMenu() }
                .accessibilityLabel("Close menu")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("menu.scrim")

            Group {
                if page == .root {
                    // Fits without scrolling in portrait; scrolls in landscape / large text.
                    ViewThatFits(in: .vertical) {
                        root.padding(18)
                        ScrollView { root.padding(18) }
                            .scrollIndicators(.hidden)
                    }
                } else {
                    ScrollView {
                        Group {
                            switch page {
                            case .favorites: FavoritesPage(controller: controller, back: { page = .root })
                            case .timer: TimerPage(controller: controller, back: { page = .root })
                            case .settings: SettingsPage(controller: controller, back: { page = .root })
                            case .about, .root: AboutPage(back: { page = .root })
                            }
                        }
                        .padding(18)
                    }
                    .bounceOnlyWhenScrollable()
                    .scrollIndicators(.hidden)   // system indicator is a neutral light bar
                }
            }
            .frame(maxWidth: 460)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color(palette.panel))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Color(palette.panelBorder), lineWidth: 1))
            )
            .padding(.horizontal, 12)
            .padding(.top, 24)
            .padding(.bottom, 8)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { controller.closeMenu() }
        }
        .foregroundStyle(Color(palette.text))
        .buttonStyle(.plain)                     // no system blue/grey button rendering
    }

    private var root: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Screen Light").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Text(statusLine).font(.callout).foregroundStyle(Color(palette.secondaryText))
                }
                Spacer()
                Button { controller.closeMenu() } label: {
                    Image(systemName: "xmark").font(.body.weight(.semibold)).frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Close menu")
                .accessibilityIdentifier("menu.close")
            }
            if tools.mode == .screenLight {
                PanelRowButton(title: controller.isOn ? "Turn light off" : "Turn light on",
                               systemImage: controller.isOn ? "moon" : "lightbulb", identifier: "menu.power") {
                    controller.toggleOn()
                    controller.closeMenu()
                }
                PanelRowButton(title: controller.isLocked ? "Unlock" : "Lock", systemImage: controller.isLocked ? "lock.open" : "lock",
                               identifier: "menu.lock") {
                    controller.closeMenu()
                    controller.toggleLock()
                }
            } else {
                PanelRowButton(title: "Screen light", systemImage: "lightbulb", identifier: "menu.screenLight") {
                    controller.returnToScreenLight()
                }
            }
            // Secondary tools: offered only where the hardware exists (capability detection).
            if tools.torchSupported, tools.mode != .torch {
                PanelRowButton(title: "Rear torch", systemImage: "flashlight.on.fill", identifier: "menu.torch") {
                    controller.enterTorch()
                }
            }
            if tools.inspectionSupported, tools.mode != .inspection {
                PanelRowButton(title: "Inspect with camera", systemImage: "camera.viewfinder", identifier: "menu.inspect") {
                    controller.enterInspection()
                }
            }
            PanelRowButton(title: "Favorites", systemImage: "star", detail: "\(controller.favorites.count)",
                           identifier: "menu.favorites") { page = .favorites }
            PanelRowButton(title: "Sleep timer", systemImage: "timer",
                           detail: controller.timerRemaining.map { LightController.formatRemaining($0) },
                           identifier: "menu.timer") { page = .timer }
            PanelRowButton(title: "Settings", systemImage: "slider.horizontal.3", identifier: "menu.settings") { page = .settings }
            PanelRowButton(title: "About", systemImage: "info.circle", identifier: "menu.about") { page = .about }
        }
    }

    private var statusLine: String {
        switch tools.mode {
        case .torch:
            return tools.torchOn ? "Rear torch · \(Int((tools.prefs.torchIntensity * 100).rounded()))%" : "Rear torch · Off"
        case .inspection:
            return tools.recording.isActive ? "Inspecting · Recording" : "Inspecting"
        case .screenLight:
            break
        }
        let name = Spectrum.describe(position: controller.level.colorPosition)
        return controller.isOn ? "\(name) · \(controller.level.intensityPercent)%" : "\(name) · Off"
    }
}
