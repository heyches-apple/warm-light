import Foundation

/// Everything the app persists, in one versioned envelope (DECISIONS D-09).
/// Persisted: last selected light, settings, favorites (ordered).
/// Never persisted: on/off, lock, timer, fade, system brightness baseline.
public struct PersistedState: Equatable, Sendable, Codable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int = PersistedState.currentSchemaVersion
    public var lastLevel: LightLevel = .firstLaunch
    public var settings: Settings = Settings()
    public var favorites: [Favorite] = Favorite.starters
    /// Starters are seeded once; deleting them all must not bring them back.
    public var hasSeededFavorites: Bool = true

    public init() {}

    public static let firstLaunch = PersistedState()

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, lastLevel, settings, favorites, hasSeededFavorites
    }

    /// Lenient decode: each section falls back independently; one corrupt favorite is dropped
    /// without discarding the others; duplicate IDs keep the first occurrence (stable order).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = (try? c.decode(Int.self, forKey: .schemaVersion)) ?? 0
        lastLevel = (try? c.decode(LightLevel.self, forKey: .lastLevel)) ?? .firstLaunch
        settings = (try? c.decode(Settings.self, forKey: .settings)) ?? Settings()
        let lossy = (try? c.decode([Lossy<Favorite>].self, forKey: .favorites))
        hasSeededFavorites = (try? c.decode(Bool.self, forKey: .hasSeededFavorites)) ?? (lossy != nil)
        if let lossy {
            var seen = Set<UUID>()
            favorites = lossy.compactMap(\.value).filter { seen.insert($0.id).inserted }
        } else {
            favorites = hasSeededFavorites ? [] : Favorite.starters
            hasSeededFavorites = true
        }
        PersistedState.migrate(&self)
    }

    /// Schema migrations. v0 (no version field) → v1: no structural change.
    static func migrate(_ s: inout PersistedState) {
        if s.schemaVersion < 1 { s.schemaVersion = 1 }
    }
}

/// Decodes an element, yielding nil instead of failing the whole array.
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}
