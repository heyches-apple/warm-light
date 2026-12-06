import AppIntents
import Foundation
import ScreenLightCore

// Siri, Shortcuts, Spotlight and the Action Button (via Shortcuts) — all in-app, no extension.
// Every intent opens the app; none promises background illumination (ACCEPTANCE E01).

struct FavoriteEntity: AppEntity, Identifiable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Favorite light"
    static let defaultQuery = FavoriteQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct FavoriteQuery: EntityQuery {
    @MainActor
    private func all() -> [FavoriteEntity] {
        AppModel.shared.controller.favorites.map { FavoriteEntity(id: $0.id, name: $0.name) }
    }

    func entities(for identifiers: [UUID]) async throws -> [FavoriteEntity] {
        await all().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [FavoriteEntity] {
        await all()
    }
}

struct OpenLightIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Screen Light"
    static let description = IntentDescription("Opens Screen Light with your last light turned on.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentRouter.shared.request(.lastLight)
        return .result()
    }
}

struct ApplyFavoriteIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Favorite Light"
    static let description = IntentDescription("Opens Screen Light set to one of your favorites.")
    static let openAppWhenRun = true

    @Parameter(title: "Favorite")
    var favorite: FavoriteEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentRouter.shared.request(.favorite(favorite.id))
        return .result()
    }
}

struct ScreenLightShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenLightIntent(),
                    phrases: ["Open \(.applicationName)", "Turn on \(.applicationName)"],
                    shortTitle: "Open Light",
                    systemImageName: "lightbulb")
        AppShortcut(intent: ApplyFavoriteIntent(),
                    phrases: ["Open \(\.$favorite) in \(.applicationName)"],
                    shortTitle: "Favorite Light",
                    systemImageName: "star")
    }
}
