import Foundation
import ScreenLightCore
import UIKit

/// External entry points (App Intents, quick actions) all reduce to one of these commands.
/// Every entry point opens the app: the light only exists while the app is in the foreground.
enum LaunchCommand: Equatable, Sendable {
    case lastLight
    case favorite(UUID)

    static let urlScheme = "screenlight"

    /// `screenlight://light` and `screenlight://favorite/<uuid>` (widgets, controls). Any app or
    /// web page can open a URL scheme, so it can only ever reach the screen light — never the
    /// torch, camera or microphone (DECISIONS D-19). Unknown URLs are ignored.
    init?(url: URL) {
        guard url.scheme?.lowercased() == LaunchCommand.urlScheme else { return nil }
        switch url.host?.lowercased() {
        case "light":
            self = .lastLight
        case "favorite":
            guard let id = url.pathComponents.dropFirst().first.flatMap(UUID.init(uuidString:)) else { return nil }
            self = .favorite(id)
        default:
            return nil
        }
    }
}

/// Queues commands that arrive before the app model is ready, then delivers them in order.
@MainActor
final class IntentRouter {
    static let shared = IntentRouter()
    private var handler: ((LaunchCommand) -> Void)?
    private var pending: [LaunchCommand] = []

    func attach(_ handler: @escaping (LaunchCommand) -> Void) {
        self.handler = handler
        let queued = pending
        pending.removeAll()
        queued.forEach(handler)
    }

    func request(_ command: LaunchCommand) {
        if let handler { handler(command) } else { pending.append(command) }
    }
}

/// Home Screen quick actions: the last light plus the first three favorites.
enum QuickActions {
    static let lastLightType = "screenlight.lastLight"
    static let favoriteType = "screenlight.favorite"

    @MainActor
    static func update(favorites: [Favorite]) {
        var items = [UIApplicationShortcutItem(type: lastLightType, localizedTitle: "Last light",
                                               localizedSubtitle: nil,
                                               icon: UIApplicationShortcutIcon(systemImageName: "lightbulb"))]
        items += favorites.prefix(3).map { fav in
            UIApplicationShortcutItem(type: favoriteType, localizedTitle: fav.name,
                                      localizedSubtitle: Favorite.autoName(for: fav.level),
                                      icon: UIApplicationShortcutIcon(systemImageName: "star"),
                                      userInfo: ["id": fav.id.uuidString as NSString])
        }
        UIApplication.shared.shortcutItems = items
    }

    static func command(for item: UIApplicationShortcutItem) -> LaunchCommand? {
        switch item.type {
        case lastLightType: return .lastLight
        case favoriteType:
            guard let s = item.userInfo?["id"] as? String, let id = UUID(uuidString: s) else { return nil }
            return .favorite(id)
        default: return nil
        }
    }
}
