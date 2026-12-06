import Foundation
import Testing
@testable import ScreenLightCore

/// G13, G20, G21
@MainActor
@Suite("Favorites")
struct FavoritesTests {
    @Test func startersAreSeededOnceAndDeletable() {
        let h = Harness()
        #expect(h.controller.favorites.map(\.name) == ["Midnight", "Bedside", "Reading", "Utility"])
        for f in h.controller.favorites { h.controller.deleteFavorite(id: f.id) }
        #expect(h.controller.favorites.isEmpty)           // deleting the last favorite is safe
        let reloaded = Harness(state: h.store.state)
        #expect(reloaded.controller.favorites.isEmpty)    // not reseeded
    }

    @Test func createApplyRenameUpdateReorderDelete() {
        let h = Harness()
        let a = h.controller.addFavoriteFromCurrent()
        #expect(a.name == "Amber 20%")
        #expect(h.controller.favorites.last == a)
        h.controller.renameFavorite(id: a.id, to: "  Night\nwalk  ")
        #expect(h.controller.favorites.last?.name == "Night walk")
        h.controller.renameFavorite(id: a.id, to: "   ")
        #expect(h.controller.favorites.last?.name == "Night walk")       // empty rename rejected
        h.controller.applyFavorite(id: Favorite.starters[3].id)
        #expect(h.controller.level == Favorite.starters[3].level)
        h.controller.updateFavoriteToCurrent(id: a.id)
        #expect(h.controller.favorites.last?.level == Favorite.starters[3].level)
        h.controller.moveFavorite(from: 4, to: 0)
        #expect(h.controller.favorites.first?.id == a.id)
        h.controller.deleteFavorite(id: a.id)
        #expect(!h.controller.favorites.contains { $0.id == a.id })
        // Persisted immediately.
        #expect(h.store.state?.favorites == h.controller.favorites)
    }

    @Test func applyingFavoriteTurnsOnAndClampsToLimits() {
        var s = PersistedState(); s.settings.minIntensity = 0.1
        let h = Harness(state: s)
        h.controller.setOn(false)
        h.controller.applyFavorite(id: Favorite.starters[0].id)   // Midnight: 4% < min 10%
        #expect(h.controller.isOn)
        #expect(h.controller.level.intensity == 0.1)
    }

    @Test func noArbitraryLimit() {
        let h = Harness()
        for _ in 0..<500 { h.controller.addFavoriteFromCurrent() }
        #expect(h.controller.favorites.count == 504)
        let reloaded = Harness(state: h.store.state)
        #expect(reloaded.controller.favorites.map(\.id) == h.controller.favorites.map(\.id))
    }

    @Test func nameLengthIsCapped() {
        let f = Favorite(name: String(repeating: "x", count: 100), level: .firstLaunch)
        #expect(f.name.count == Favorite.maxNameLength)
    }
}

@Suite("Persistence (G20)")
struct PersistenceTests {
    func tempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("screenlight-tests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("state.json")
    }

    @Test func roundTripsThroughFile() throws {
        let store = FileStateStore(url: tempURL())
        #expect(store.load().1 == .fresh)
        var s = PersistedState()
        s.lastLevel = LightLevel(intensity: 0.33, colorPosition: 0.77)
        s.settings.discreteColor = true
        s.favorites.append(Favorite(name: "Mine", level: s.lastLevel))
        try store.save(s)
        let (loaded, outcome) = store.load()
        #expect(outcome == .loaded)
        #expect(loaded == s)
    }

    @Test func invalidValuesClamp() throws {
        let json = """
        {"schemaVersion":1,"lastLevel":{"intensity":7,"colorPosition":-3},
         "settings":{"sensitivity":99,"momentum":-1,"meterHoldSeconds":0,"minIntensity":0.9,"maxIntensity":0.1,
                     "timerMinutes":10,"timerFadeMinutes":50,"meterOpacity":"loud"},
         "favorites":[]}
        """
        let s = try JSONDecoder().decode(PersistedState.self, from: Data(json.utf8))
        #expect(s.lastLevel == LightLevel(intensity: 1, colorPosition: 0))
        #expect(s.settings.sensitivity == 2 && s.settings.momentum == 0)
        #expect(s.settings.meterHoldSeconds == 0.3)
        #expect(s.settings.minIntensity == 0.1 && s.settings.maxIntensity == 0.9)   // reordered
        #expect(s.settings.timerFadeMinutes == 10)                                 // ≤ duration
        #expect(s.settings.meterOpacity == Settings().meterOpacity)               // bad type → default
    }

    @Test func corruptFavoriteIsDroppedOthersKeptInOrder() throws {
        let a = UUID(), b = UUID()
        let json = """
        {"schemaVersion":1,"favorites":[
          {"id":"\(a)","name":"A","level":{"intensity":0.1,"colorPosition":0.1}},
          {"id":"not-a-uuid","name":"Bad","level":{}},
          {"id":"\(b)","name":"B","level":{"intensity":0.2,"colorPosition":0.2}},
          {"id":"\(a)","name":"Dup","level":{"intensity":0.3,"colorPosition":0.3}}]}
        """
        let s = try JSONDecoder().decode(PersistedState.self, from: Data(json.utf8))
        #expect(s.favorites.map(\.id) == [a, b])
        #expect(s.favorites.map(\.name) == ["A", "B"])
    }

    @Test func corruptFileIsPreservedAndDefaultsUsed() throws {
        let url = tempURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{not json".utf8).write(to: url)
        let (state, outcome) = FileStateStore(url: url).load()
        #expect(state == .firstLaunch)
        guard case let .recoveredFromCorruption(path) = outcome else { Issue.record("expected recovery"); return }
        #expect(FileManager.default.fileExists(atPath: path))
        #expect(try String(contentsOfFile: path, encoding: .utf8) == "{not json")
    }

    @Test func legacyUnversionedFileMigrates() throws {
        let json = #"{"lastLevel":{"intensity":0.4,"colorPosition":0.5}}"#
        let s = try JSONDecoder().decode(PersistedState.self, from: Data(json.utf8))
        #expect(s.schemaVersion == PersistedState.currentSchemaVersion)
        #expect(s.lastLevel.intensity == 0.4)
        #expect(s.favorites == Favorite.starters)         // never seeded before → seed
    }

    @Test func unknownFieldsAreIgnored() throws {
        let json = #"{"schemaVersion":2,"future":{"x":1},"settings":{"haptics":false,"newThing":3},"favorites":[]}"#
        let s = try JSONDecoder().decode(PersistedState.self, from: Data(json.utf8))
        #expect(s.settings.haptics == false)
        #expect(s.favorites.isEmpty)
    }

    @MainActor
    @Test func saveFailureDoesNotCrashOrLoseState() {
        let h = Harness()
        h.store.failSaves = true
        h.controller.addFavoriteFromCurrent()
        #expect(h.controller.lastSaveError != nil)
        #expect(h.controller.favorites.count == 5)
    }

    @MainActor
    @Test func temporaryStateIsNotPersisted() {
        let h = Harness()
        h.controller.startTimer()
        h.controller.setLocked(true)
        h.controller.setOn(false)
        h.controller.addFavoriteFromCurrent()             // forces a save
        let reloaded = Harness(state: h.store.state)
        #expect(reloaded.controller.isOn && !reloaded.controller.isLocked && reloaded.controller.timer == nil)
    }
}

@MainActor
@Suite("Settings (G21)")
struct SettingsTests {
    @Test func limitsClampCurrentLevelAndStayConsistent() {
        var s = PersistedState(); s.lastLevel = LightLevel(intensity: 0.9, colorPosition: 0.95)
        let h = Harness(state: s)
        h.controller.updateSettings { $0.maxIntensity = 0.5; $0.coolestColor = 0.6 }
        #expect(h.controller.level.intensity == 0.5)
        #expect(h.controller.level.colorPosition == 0.6)
        h.controller.updateSettings { $0.minIntensity = 0.48 }
        #expect(h.controller.settings.maxIntensity - h.controller.settings.minIntensity >= Settings.minimumSpan - 1e-12)
    }

    @Test func sensitivityChangesGestureGain() {
        func travel(_ sensitivity: Double) -> Double {
            var s = PersistedState(); s.settings.sensitivity = sensitivity
            s.lastLevel = LightLevel(intensity: 0.1, colorPosition: 0.5)
            let h = Harness(state: s)
            h.play(Trace.drag(dx: 0, dy: -150, duration: 2, start: 1_001))
            return h.controller.level.intensity - 0.1
        }
        #expect(travel(2.0) > travel(1.0) * 1.8)
        #expect(travel(0.5) < travel(1.0) * 0.6)
    }

    @Test func discreteModeChangesEmittedColorOnly() {
        var s = PersistedState(); s.lastLevel = LightLevel(intensity: 0.5, colorPosition: 0.30)
        let h = Harness(state: s)
        let continuous = h.controller.selectedColor
        h.controller.updateSettings { $0.discreteColor = true }
        #expect(h.controller.selectedColor == Spectrum.landmark(id: "amber")!.color)
        #expect(h.controller.selectedColor != continuous)
        #expect(h.controller.level.colorPosition == 0.30)
    }

    @Test func resetRestoresDefaultsButKeepsFavoritesAndLevel() {
        let h = Harness()
        h.controller.addFavoriteFromCurrent(name: "Keep")
        h.controller.updateSettings { $0.sensitivity = 1.7; $0.showNumbers = false; $0.keepAwake = false }
        h.controller.resetSettings()
        #expect(h.controller.settings == Settings())
        #expect(h.controller.favorites.contains { $0.name == "Keep" })
    }

    @Test func settingsPersistAfterDebounce() {
        let h = Harness()
        h.controller.updateSettings { $0.meterOpacity = 0.4 }
        h.wait(0.6)
        #expect(h.store.state?.settings.meterOpacity == 0.4)
    }

    @Test func offStatePaletteIsNoBrighterThanMinimumLight() {
        let h = Harness()
        h.controller.setOn(false)
        let min = BrightnessMapping.output(intensity: 0, color: h.controller.selectedColor).color
        for c in h.controller.palette.allColors { #expect(c.isNoBrighterPerChannel(than: min, tolerance: 1.0 / 512)) }
    }
}

@Suite("Settings range editing")
struct SettingsRangeEditingTests {
    @Test func editingOneEndNeverMovesTheOther() {
        var s = Settings()
        s.setMaxIntensity(0.5)
        s.setMinIntensity(0.9)                 // dragged past max: stops at max − span
        #expect(s.maxIntensity == 0.5)
        #expect(abs(s.minIntensity - 0.45) < 1e-12)
        s.setWarmestColor(0.3)
        s.setCoolestColor(0.1)                 // dragged below warmest: stops at warmest + span
        #expect(s.warmestColor == 0.3)
        #expect(abs(s.coolestColor - 0.35) < 1e-12)
        #expect(s.validated() == s)
    }
}
