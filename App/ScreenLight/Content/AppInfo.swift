import Foundation

/// About-page content. External destinations are centralized here and are ALL unset until the
/// owner configures and verifies them (no fake links; storefront rules must be checked first —
/// see docs/DECISIONS.md D-12). The About page hides any section whose link is nil.
enum AppInfo {
    static let name = "Screen Light"

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    struct Links {
        var feedback: URL?
        var roadmap: URL?
        var support: URL?
        var recognition: URL?
        var otherUtilities: URL?
    }

    /// Owner decision pending: platform (Ko-fi / GitHub Sponsors / Patreon), public roadmap and
    /// issue tracker URLs. Leave nil until real, verified destinations exist.
    static let links = Links()

    static let privacy = """
    Screen Light collects no data. There are no accounts, ads, analytics or tracking, and it \
    needs no network connection. Your settings and favorites are stored only on this device.
    """

    static let freeware = "Screen Light is free, with every feature available to everyone."

    static let gestureGuide: [(symbol: String, text: String)] = [
        ("arrow.up.and.down", "Swipe up or down anywhere to brighten or dim."),
        ("arrow.left.and.right", "Swipe right for whiter light, left for redder light."),
        ("hare", "Swipe quickly to move farther; flick to jump to the end."),
        ("hand.tap", "Tap to show the meters. Double tap to turn the light off or back on."),
        ("hand.point.up.left", "Press and hold to open this menu."),
        ("lock", "When locked, press and hold a little longer to unlock."),
        ("accessibility", "With VoiceOver, swipe up or down to adjust and use the actions rotor for colour, power, lock and menu.")
    ]

    static let disclaimer = """
    The deep red setting is visible red light, not infrared. Screen Light makes no medical or \
    night-vision claims. iOS may limit brightness when the device is hot.
    """

    struct Release { let version: String; let notes: [String] }

    static let releases: [Release] = [
        Release(version: "0.1.0", notes: [
            "Gesture-first light with continuous red-to-white colour",
            "Transient meters, lock, favorites, sleep timer with fade",
            "Shortcuts, Siri and Home Screen quick actions"
        ])
    ]
}
