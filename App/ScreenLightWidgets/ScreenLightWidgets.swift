import AppIntents
import SwiftUI
import WidgetKit

// Widget extension (DECISIONS D-19). Static entry points only: no shared data, so no App Group.
// Both open the app on the screen light via `screenlight://light`, which the app maps to the
// same command as the "Open Screen Light" intent. No entry point opens the torch or camera.

enum WidgetLink {
    static let light = URL(string: "screenlight://light")!
}

@main
struct ScreenLightWidgets: WidgetBundle {
    var body: some Widget {
        OpenLightWidget()
        if #available(iOS 18.0, *) {
            OpenLightControl()
        }
    }
}

// MARK: Lock Screen (iOS 16+ accessory families)

struct OpenLightEntry: TimelineEntry {
    let date: Date
}

struct StaticProvider: TimelineProvider {
    func placeholder(in context: Context) -> OpenLightEntry { OpenLightEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (OpenLightEntry) -> Void) {
        completion(OpenLightEntry(date: .now))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<OpenLightEntry>) -> Void) {
        completion(Timeline(entries: [OpenLightEntry(date: .now)], policy: .never))
    }
}

struct OpenLightWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ScreenLight.open", provider: StaticProvider()) { _ in
            OpenLightWidgetView()
        }
        .configurationDisplayName("Screen Light")
        .description("Opens the screen light.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct OpenLightWidgetView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .widgetURL(WidgetLink.light)
            .accessibilityLabel("Open Screen Light")
            .modifier(EmptyWidgetBackground())
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryRectangular:
            HStack(spacing: 6) {
                Image(systemName: "lightbulb.fill")
                Text("Screen Light").font(.headline)
            }
        case .accessoryInline:
            Label("Screen Light", systemImage: "lightbulb.fill")
        default:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "lightbulb.fill").font(.title2)
            }
        }
    }
}

/// iOS 17+ requires a container background; accessory widgets use the system's own.
struct EmptyWidgetBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.containerBackground(for: .widget) { Color.clear }
        } else {
            content
        }
    }
}

// MARK: Control Center / Lock Screen control / Action Button (iOS 18+)

@available(iOS 18.0, *)
struct OpenLightControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ScreenLight.openControl") {
            ControlWidgetButton(action: OpenURLIntent(WidgetLink.light)) {
                Label("Screen Light", systemImage: "lightbulb.fill")
            }
        }
        .displayName("Screen Light")
        .description("Opens the screen light.")
    }
}
