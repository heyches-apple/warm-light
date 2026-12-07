import ScreenLightCore
import SwiftUI
import UIKit

// Shared building blocks for the torch and inspection screens. These screens are black or show
// the camera image, so marks use the palette's text colours (the selected hue at a readable
// level), never system colours or white.

/// Vertical level meter (torch intensity). `effective` marks the hardware readback when it
/// differs noticeably from the request.
struct ToolLevelMeter: View {
    @Environment(\.safePalette) private var palette
    let value: Double
    var effective: Double?
    let label: String

    var body: some View {
        VStack(spacing: 6) {
            Text(label).font(.caption.monospacedDigit().weight(.semibold))
            GeometryReader { geo in
                let h = geo.size.height
                ZStack(alignment: .bottom) {
                    Capsule().stroke(Color(palette.secondaryText), lineWidth: 1.5)
                    Capsule().fill(Color(palette.secondaryText)).frame(height: max(6, h * value))
                    if let effective {
                        Rectangle().fill(Color(palette.text)).frame(width: 22, height: 2)
                            .offset(y: -h * effective + 1)
                    }
                }
            }
            .frame(width: 12)
        }
        .foregroundStyle(Color(palette.text))
        .accessibilityHidden(true)
    }
}

/// Horizontal zoom meter on a logarithmic scale.
struct ZoomMeter: View {
    @Environment(\.safePalette) private var palette
    let zoom: Double
    let minZoom: Double
    let maxZoom: Double

    var body: some View {
        VStack(spacing: 4) {
            Text(String(format: "%.1f×", zoom)).font(.caption.monospacedDigit().weight(.semibold))
            GeometryReader { geo in
                let f = ZoomMapping.fraction(of: zoom, min: minZoom, max: maxZoom)
                ZStack(alignment: .leading) {
                    Capsule().stroke(Color(palette.secondaryText), lineWidth: 1.5).frame(height: 8)
                    Capsule().fill(Color(palette.text)).frame(width: 5, height: 20)
                        .offset(x: (geo.size.width - 5) * f)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 22)
        }
        .foregroundStyle(Color(palette.text))
        .accessibilityHidden(true)
    }
}

/// Round icon button on a dark disc, readable over any camera image.
struct ToolButton: View {
    @Environment(\.safePalette) private var palette
    let systemImage: String
    let label: String
    var size: CGFloat = 52
    var prominent = false
    var disabled = false
    var identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.4, weight: .semibold))
                .frame(width: size, height: size)
                .foregroundStyle(Color(prominent ? palette.panel : palette.text))
                .background(Circle().fill(prominent ? Color(palette.controlFill) : Color.black.opacity(0.55)))
                .overlay(Circle().stroke(Color(palette.panelBorder), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}

/// Dark card used for in-place states (permission off, paused, interrupted).
struct ToolCard<Content: View>: View {
    @Environment(\.safePalette) private var palette
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(18)
            .frame(maxWidth: 420, alignment: .leading)
            .foregroundStyle(Color(palette.text))
            .background(RoundedRectangle(cornerRadius: 18).fill(Color(palette.panel).opacity(0.96)))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color(palette.panelBorder), lineWidth: 1))
            .padding(16)
    }
}

enum SystemActions {
    /// Presents the system share sheet (a system surface the app cannot tint; D-06 limits).
    @MainActor
    static func share(_ items: [Any]) {
        guard !items.isEmpty,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let root = scene.windows.first(where: \.isKeyWindow)?.rootViewController ?? scene.windows.first?.rootViewController
        else { return }
        var top = root
        while let presented = top.presentedViewController { top = presented }
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let pop = vc.popoverPresentationController {
            pop.sourceView = top.view
            pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 80, width: 1, height: 1)
        }
        top.present(vc, animated: true)
    }

    @MainActor
    static func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    @MainActor
    static func copy(_ text: String) { UIPasteboard.general.string = text }
}
