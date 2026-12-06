import Foundation

public enum LoadOutcome: Equatable, Sendable {
    case fresh
    case loaded
    /// File was unreadable; it was preserved at `backupPath` and defaults were used.
    case recoveredFromCorruption(backupPath: String)
}

public protocol StateStore: AnyObject {
    func load() -> (PersistedState, LoadOutcome)
    func save(_ state: PersistedState) throws
}

/// JSON file in Application Support with atomic replacement writes.
public final class FileStateStore: StateStore {
    public let url: URL
    private let fileManager: FileManager

    public init(url: URL, fileManager: FileManager = .default) {
        self.url = url
        self.fileManager = fileManager
    }

    /// Default location: Application Support/ScreenLight/state.json
    public static func defaultURL(fileManager: FileManager = .default) -> URL {
        let base = (try? fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                         appropriateFor: nil, create: true))
            ?? fileManager.temporaryDirectory
        return base.appendingPathComponent("ScreenLight", isDirectory: true).appendingPathComponent("state.json")
    }

    public func load() -> (PersistedState, LoadOutcome) {
        guard fileManager.fileExists(atPath: url.path) else { return (.firstLaunch, .fresh) }
        do {
            let data = try Data(contentsOf: url)
            let state = try JSONDecoder().decode(PersistedState.self, from: data)
            return (state, .loaded)
        } catch {
            // Never destroy user data: keep the unreadable file beside the new one.
            let backup = url.deletingPathExtension()
                .appendingPathExtension("corrupt-\(Int(Date().timeIntervalSince1970)).json")
            try? fileManager.moveItem(at: url, to: backup)
            return (.firstLaunch, .recoveredFromCorruption(backupPath: backup.path))
        }
    }

    public func save(_ state: PersistedState) throws {
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(state).write(to: url, options: [.atomic])
    }
}

/// In-memory store for tests and UI-test launches.
public final class InMemoryStateStore: StateStore {
    public var state: PersistedState?
    public private(set) var saveCount = 0
    public var failSaves = false

    public init(state: PersistedState? = nil) { self.state = state }

    public func load() -> (PersistedState, LoadOutcome) {
        if let state { return (state, .loaded) }
        return (.firstLaunch, .fresh)
    }

    public func save(_ state: PersistedState) throws {
        if failSaves { throw CocoaError(.fileWriteUnknown) }
        self.state = state
        saveCount += 1
    }
}
