import Foundation
import Testing
@testable import ScreenLightCore

/// Recognition presentation, identifier safety and code handling (R03, R04, R06–R09).
@Suite("Recognition models")
struct RecognitionModelTests {
    private func line(_ t: String, _ c: Double = 0.9, x: Double = 0.1, y: Double, h: Double = 0.04) -> RecognizedLine {
        RecognizedLine(text: t, confidence: c, box: NormalizedRect(x: x, y: y, width: 0.3, height: h))
    }

    // R03: line structure preserved in reading order (Vision origin is bottom-left).
    @Test func readingOrderIsTopDownThenLeftToRight() {
        let r = TextRecognitionResult(lines: [
            line("bottom", y: 0.1),
            line("right", x: 0.6, y: 0.805),
            line("left", x: 0.1, y: 0.8),
            line("middle", y: 0.5)
        ])
        #expect(r.text == "left\nright\nmiddle\nbottom")
    }

    // R04
    @Test func uncertainLinesAndIdentifiersAreFlagged() {
        let r = TextRecognitionResult(lines: [
            RecognizedLine(text: "S/N 4B7X9Q21", confidence: 0.42, alternatives: ["S/N 4B7X9O21", "S/N 4B7X9Q21"],
                           box: NormalizedRect(x: 0, y: 0.5, width: 1, height: 0.05)),
            line("Made in Mexico", y: 0.3)
        ])
        #expect(r.uncertainLines.map(\.text) == ["S/N 4B7X9Q21"])
        #expect(r.uncertainLines[0].alternatives == ["S/N 4B7X9O21"])     // own text removed
        #expect(r.identifierLines.map(\.text) == ["S/N 4B7X9Q21"])
        #expect(!r.lines[1].looksLikeIdentifier)
        #expect(line("0123456789", y: 0).looksLikeIdentifier)
        #expect(!line("Tel 555", y: 0).looksLikeIdentifier)
    }

    @Test func whitespaceOnlyResultIsEmpty() {
        #expect(TextRecognitionResult(lines: [line("  ", y: 0.5)]).isEmpty)
        #expect(TextRecognitionResult(lines: []).isEmpty)
    }

    // R06: UPC-A arrives as EAN-13 with a leading zero; the payload itself is never altered.
    @Test func upcAIsRecognisedInsideEAN13() {
        let code = DecodedCode(id: 0, symbology: .ean13, payload: "0036000291452")
        #expect(code.content == .productNumber("0036000291452", upcA: "036000291452", checkDigitValid: true))
        #expect(code.formatLabel == "UPC-A (EAN-13)")
        #expect(code.payload == "0036000291452")
        let ean = DecodedCode(id: 1, symbology: .ean13, payload: "4006381333931")
        #expect(ean.content == .productNumber("4006381333931", upcA: nil, checkDigitValid: true))
        #expect(ean.formatLabel == "EAN-13")
    }

    @Test func checkDigitsCatchMisreads() {
        #expect(GTIN.hasValidCheckDigit("96385074"))        // EAN-8
        #expect(GTIN.hasValidCheckDigit("036000291452"))    // UPC-A
        #expect(!GTIN.hasValidCheckDigit("036000291453"))
        #expect(GTIN.hasValidCheckDigit("04252614"))        // UPC-E (expands to 042100005264)
        #expect(!GTIN.hasValidCheckDigit("12a45678"))
        let bad = DecodedCode(id: 0, symbology: .ean13, payload: "4006381333932")
        #expect(bad.content == .productNumber("4006381333932", upcA: nil, checkDigitValid: false))
    }

    // R09: only http(s) is openable, and only with host shown; other schemes are text.
    @Test func linksAndSchemesAreClassified() {
        #expect(CodeContent.classify(payload: "https://Example.org/a?b=1", symbology: .qr)
                == .webLink(URL(string: "https://Example.org/a?b=1")!, host: "example.org"))
        #expect(CodeContent.classify(payload: "tel:+15551234", symbology: .qr) == .otherScheme("tel"))
        #expect(CodeContent.classify(payload: "WIFI:S:home;T:WPA;P:secret;;", symbology: .qr) == .otherScheme("wifi"))
        #expect(CodeContent.classify(payload: "javascript:alert(1)", symbology: .qr) == .otherScheme("javascript"))
        #expect(CodeContent.classify(payload: "Serial 12:30", symbology: .code128) == .text)
        #expect(CodeContent.classify(payload: "https://", symbology: .qr) == .otherScheme("https"))
        #expect(CodeContent.classify(payload: "ABC-123", symbology: .code39) == .text)
    }

    @Test func suspiciousHostsAreWarned() {
        #expect(CodeContent.hostWarnings(for: URL(string: "https://example.org")!).isEmpty)
        #expect(CodeContent.hostWarnings(for: URL(string: "https://xn--pple-43d.com")!).count == 1)
        #expect(CodeContent.hostWarnings(for: URL(string: "https://192.168.1.1/login")!).count == 1)
        #expect(CodeContent.hostWarnings(for: URL(string: "https://bank.com@evil.example")!).count == 1)
        #expect(CodeContent.hostWarnings(for: URL(string: "http://example.org")!).count == 1)
    }

    // R07
    @Test func duplicateCodesCollapseAndOthersStayDistinct() {
        let codes = DecodedCode.unique([(.qr, "a"), (.qr, "a"), (.code128, "a"), (.qr, "b")])
        #expect(codes.map(\.payload) == ["a", "a", "b"])
        #expect(codes.map(\.id) == [0, 1, 2])
        #expect(codes.map(\.symbology) == [.qr, .code128, .qr])
    }
}

/// Tool preferences persistence (T06, schema 2 migration).
@Suite("Tool preferences persistence")
struct ToolPreferencesPersistenceTests {
    @Test func roundTripAndClamping() throws {
        var s = PersistedState()
        s.tools.torchIntensity = 0.75
        s.tools.videoQuality = .uhd4K
        s.tools.recordAudio = true
        let back = try JSONDecoder().decode(PersistedState.self, from: JSONEncoder().encode(s))
        #expect(back.tools == s.tools && back.schemaVersion == 2)
        let wild = #"{"tools":{"torchIntensity":9,"previewBrightness":-1,"videoQuality":"8K","showGrid":true}}"#
        let t = try JSONDecoder().decode(PersistedState.self, from: Data(wild.utf8)).tools
        #expect(t.torchIntensity == 1 && t.previewBrightness == ToolPreferences.previewBrightnessRange.lowerBound)
        #expect(t.videoQuality == .hd1080 && t.showGrid)
    }

    @Test func schemaOneFileMigratesWithDefaults() throws {
        let v1 = #"{"schemaVersion":1,"lastLevel":{"intensity":0.4,"colorPosition":0.2},"favorites":[]}"#
        let s = try JSONDecoder().decode(PersistedState.self, from: Data(v1.utf8))
        #expect(s.schemaVersion == 2 && s.tools == ToolPreferences())
        #expect(s.lastLevel.intensity == 0.4)
    }

    @Test func corruptToolsSectionDoesNotLoseTheRest() throws {
        let json = #"{"schemaVersion":2,"tools":"garbage","lastLevel":{"intensity":0.4,"colorPosition":0.2}}"#
        let s = try JSONDecoder().decode(PersistedState.self, from: Data(json.utf8))
        #expect(s.tools == ToolPreferences() && s.lastLevel.intensity == 0.4)
    }
}
