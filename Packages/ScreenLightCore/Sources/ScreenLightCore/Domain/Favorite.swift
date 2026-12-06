import Foundation

/// A saved light. Identity is the stable `id`; order is the array order in `PersistedState`.
public struct Favorite: Equatable, Hashable, Sendable, Codable, Identifiable {
    public var id: UUID
    public var name: String
    public var level: LightLevel

    public static let maxNameLength = 40

    public init(id: UUID = UUID(), name: String, level: LightLevel) {
        self.id = id
        self.name = Favorite.sanitizedName(name, fallback: Favorite.autoName(for: level))
        self.level = level
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decode(UUID.self, forKey: .id)
        let level = try c.decode(LightLevel.self, forKey: .level)
        let name = (try? c.decode(String.self, forKey: .name)) ?? ""
        self.init(id: id, name: name, level: level)
    }

    /// Trims whitespace/newlines, caps length; empty → fallback.
    public static func sanitizedName(_ raw: String, fallback: String) -> String {
        let trimmed = raw.components(separatedBy: .newlines).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return fallback }
        return String(trimmed.prefix(maxNameLength))
    }

    /// Keyboard-free default name, e.g. "Amber 20%".
    public static func autoName(for level: LightLevel) -> String {
        "\(Spectrum.nearestLandmark(to: level.colorPosition).name) \(level.intensityPercent)%"
    }

    /// Editable, deletable starter examples. Seeded once (see PersistedState.hasSeededFavorites).
    public static let starters: [Favorite] = [
        Favorite(id: UUID(uuidString: "5C1E0001-0000-4000-8000-000000000001")!, name: "Midnight",
                 level: LightLevel(intensity: 0.04, colorPosition: 0.0)),
        Favorite(id: UUID(uuidString: "5C1E0001-0000-4000-8000-000000000002")!, name: "Bedside",
                 level: LightLevel(intensity: 0.18, colorPosition: 0.36)),
        Favorite(id: UUID(uuidString: "5C1E0001-0000-4000-8000-000000000003")!, name: "Reading",
                 level: LightLevel(intensity: 0.55, colorPosition: 0.62)),
        Favorite(id: UUID(uuidString: "5C1E0001-0000-4000-8000-000000000004")!, name: "Utility",
                 level: LightLevel(intensity: 0.9, colorPosition: 0.95))
    ]
}

extension Array where Element == Favorite {
    /// Moves the element at `from` to `to` (both clamped). Order of other elements is preserved.
    public mutating func moveFavorite(from: Int, to: Int) {
        guard indices.contains(from) else { return }
        let item = remove(at: from)
        insert(item, at: Swift.min(Swift.max(to, 0), count))
    }
}
