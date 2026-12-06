import ScreenLightCore
import SwiftUI

/// About (G26): real version, instructions, privacy, release history. External sections appear
/// only when AppInfo.links holds a configured destination. No donation prompts anywhere.
struct AboutPage: View {
    let back: () -> Void
    @Environment(\.safePalette) private var palette
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageHeader(title: "About", back: back)
            VStack(alignment: .leading, spacing: 2) {
                Text(AppInfo.name).font(.headline)
                Text("Version \(AppInfo.version)").font(.callout.monospacedDigit())
                    .foregroundStyle(Color(palette.secondaryText))
                    .accessibilityIdentifier("about.version")
            }

            heading("How to use")
            ForEach(Array(AppInfo.gestureGuide.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: item.symbol).frame(width: 24).accessibilityHidden(true)
                    Text(item.text).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
            }

            heading("Privacy")
            paragraph(AppInfo.privacy)
            paragraph(AppInfo.freeware)

            heading("Release history")
            ForEach(AppInfo.releases, id: \.version) { r in
                VStack(alignment: .leading, spacing: 4) {
                    Text(r.version).font(.callout.weight(.semibold))
                    ForEach(r.notes, id: \.self) { Text("• \($0)").font(.callout) }
                }
            }

            let links: [(String, String, URL?)] = [
                ("Send feedback or report a bug", "envelope", AppInfo.links.feedback),
                ("Public roadmap", "map", AppInfo.links.roadmap),
                ("Support development", "heart", AppInfo.links.support),
                ("Supporters", "person.3", AppInfo.links.recognition),
                ("Other utilities", "square.grid.2x2", AppInfo.links.otherUtilities)
            ]
            let configured = links.compactMap { l in l.2.map { (l.0, l.1, $0) } }
            if !configured.isEmpty {
                heading("Community")
                ForEach(configured, id: \.0) { title, symbol, url in
                    PanelRowButton(title: title, systemImage: symbol, identifier: "about.link.\(symbol)") { openURL(url) }
                }
            }

            paragraph(AppInfo.disclaimer)
        }
    }

    private func heading(_ t: String) -> some View {
        Text(t.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(Color(palette.secondaryText))
            .padding(.top, 6).accessibilityAddTraits(.isHeader)
    }

    private func paragraph(_ t: String) -> some View {
        Text(t).font(.callout).fixedSize(horizontal: false, vertical: true)
    }
}
