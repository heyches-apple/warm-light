import Foundation

// Platform-neutral recognition results (DECISIONS D-18). The Vision adapter in the app fills
// these; everything about presentation, ordering, identifier safety and link handling lives
// here so it is testable without a camera.

/// Normalised rectangle, Vision convention: origin bottom-left, 0...1.
public struct NormalizedRect: Equatable, Sendable {
    public var x: Double, y: Double, width: Double, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    public var midY: Double { y + height / 2 }
    public var top: Double { y + height }
}

public struct RecognizedLine: Equatable, Sendable {
    public var text: String
    /// 0...1 as reported by the recogniser (not a calibrated probability).
    public var confidence: Double
    /// Other candidate readings, best first, excluding `text`.
    public var alternatives: [String]
    public var box: NormalizedRect

    public init(text: String, confidence: Double, alternatives: [String] = [], box: NormalizedRect) {
        self.text = text
        self.confidence = confidence
        self.alternatives = alternatives.filter { $0 != text }
        self.box = box
    }

    public static let uncertainBelow = 0.5
    public var isUncertain: Bool { confidence < RecognizedLine.uncertainBelow }

    /// Looks like a model/serial/part identifier: a word that mixes letters and digits
    /// ("4B7X9Q21", "WX-200") or a run of six or more digits. Such text is shown verbatim and
    /// flagged; it is never autocorrected (language correction is off in the recogniser).
    public var looksLikeIdentifier: Bool {
        text.split(whereSeparator: \.isWhitespace).contains { token in
            let digits = token.filter(\.isNumber).count
            let letters = token.filter(\.isLetter).count
            return (token.count >= 4 && digits >= 2 && letters >= 1) || digits >= 6
        }
    }
}

public struct TextRecognitionResult: Equatable, Sendable {
    /// In reading order (top-to-bottom, then left-to-right).
    public var lines: [RecognizedLine]

    public init(lines: [RecognizedLine]) {
        self.lines = TextRecognitionResult.readingOrder(lines)
    }

    public var isEmpty: Bool { lines.allSatisfy { $0.text.trimmingCharacters(in: .whitespaces).isEmpty } }

    /// Editable text: one recognised line per line, preserving the image's line structure.
    public var text: String { lines.map(\.text).joined(separator: "\n") }

    public var uncertainLines: [RecognizedLine] { lines.filter(\.isUncertain) }
    public var identifierLines: [RecognizedLine] { lines.filter(\.looksLikeIdentifier) }

    /// Lines whose vertical centres are within half a line height are one row; rows are ordered
    /// top-down and each row left-to-right.
    static func readingOrder(_ lines: [RecognizedLine]) -> [RecognizedLine] {
        let sorted = lines.sorted { $0.box.midY > $1.box.midY }
        var rows: [[RecognizedLine]] = []
        for line in sorted {
            if let last = rows.last?.first,
               abs(last.box.midY - line.box.midY) < max(min(last.box.height, line.box.height) / 2, 0.005) {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        return rows.flatMap { $0.sorted { $0.box.x < $1.box.x } }
    }
}

public enum Symbology: String, Equatable, Sendable, CaseIterable {
    case qr, dataMatrix, ean8, ean13, upce, code128, code39, other

    public var label: String {
        switch self {
        case .qr: return "QR code"
        case .dataMatrix: return "Data Matrix"
        case .ean8: return "EAN-8"
        case .ean13: return "EAN-13"
        case .upce: return "UPC-E"
        case .code128: return "Code 128"
        case .code39: return "Code 39"
        case .other: return "Barcode"
        }
    }
}

public struct DecodedCode: Equatable, Sendable, Identifiable {
    public let id: Int
    public let symbology: Symbology
    /// The exact decoded payload. Never altered.
    public let payload: String

    public init(id: Int, symbology: Symbology, payload: String) {
        self.id = id
        self.symbology = symbology
        self.payload = payload
    }

    public var content: CodeContent { CodeContent.classify(payload: payload, symbology: symbology) }

    /// Display name. UPC-A is reported by Vision as EAN-13 with a leading zero.
    public var formatLabel: String {
        if case .productNumber(_, let upcA, _) = content, upcA != nil, symbology == .ean13 { return "UPC-A (EAN-13)" }
        return symbology.label
    }

    /// Deduplicates identical (symbology, payload) pairs, keeping first-seen order, and numbers them.
    public static func unique(_ codes: [(Symbology, String)]) -> [DecodedCode] {
        var seen = Set<String>()
        var out: [DecodedCode] = []
        for (s, p) in codes where seen.insert("\(s.rawValue)|\(p)").inserted {
            out.append(DecodedCode(id: out.count, symbology: s, payload: p))
        }
        return out
    }
}

/// What a decoded payload is, so the interface can offer only safe, explicit actions.
public enum CodeContent: Equatable, Sendable {
    /// http/https link. Opening always needs explicit confirmation showing `host` (ACCEPTANCE R09).
    case webLink(URL, host: String)
    /// Some other URI scheme (tel:, mailto:, WIFI:, app links…): shown as text, never executed.
    case otherScheme(String)
    /// Retail product number. `upcA` is set when an EAN-13 begins with 0. `checkDigitValid`
    /// flags likely misreads.
    case productNumber(String, upcA: String?, checkDigitValid: Bool)
    case text

    public static func classify(payload: String, symbology: Symbology) -> CodeContent {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        switch symbology {
        case .ean8, .ean13, .upce:
            let digitsOnly = !trimmed.isEmpty && trimmed.allSatisfy { $0.isASCII && $0.isNumber }
            if digitsOnly {
                let upcA = symbology == .ean13 && trimmed.count == 13 && trimmed.hasPrefix("0")
                    ? String(trimmed.dropFirst()) : nil
                return .productNumber(trimmed, upcA: upcA, checkDigitValid: GTIN.hasValidCheckDigit(trimmed))
            }
        default:
            break
        }
        if let scheme = uriScheme(trimmed) {
            if (scheme == "http" || scheme == "https"),
               let url = URL(string: trimmed), let host = url.host, !host.isEmpty {
                return .webLink(url, host: host.lowercased())
            }
            return .otherScheme(scheme)
        }
        return .text
    }

    /// RFC 3986 scheme prefix ("scheme:"), lowercased; nil if the payload is not URI-like.
    static func uriScheme(_ s: String) -> String? {
        guard let colon = s.firstIndex(of: ":"), colon != s.startIndex else { return nil }
        let scheme = s[s.startIndex..<colon]
        guard let first = scheme.first, first.isASCII, first.isLetter,
              scheme.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "+-.".contains($0)) }),
              scheme.count <= 32 else { return nil }
        return scheme.lowercased()
    }

    /// A link host that deserves extra caution before opening: punycode (look-alike letters),
    /// raw IP addresses, or user-info tricks ("https://bank.com@evil.example").
    public static func hostWarnings(for url: URL) -> [String] {
        var warnings: [String] = []
        let host = url.host?.lowercased() ?? ""
        if host.split(separator: ".").contains(where: { $0.hasPrefix("xn--") }) {
            warnings.append("The address uses international characters that can imitate another site.")
        }
        if host.allSatisfy({ $0.isNumber || $0 == "." }) || host.contains(":") {
            warnings.append("The address is a raw IP number, not a named site.")
        }
        if url.user != nil {
            warnings.append("The link hides its real destination after an @ sign.")
        }
        if url.scheme?.lowercased() == "http" {
            warnings.append("The connection is not encrypted (http).")
        }
        return warnings
    }
}

/// GS1 check digit (EAN-8, UPC-A, EAN-13; UPC-E is validated after expansion).
public enum GTIN {
    public static func hasValidCheckDigit(_ digits: String) -> Bool {
        let d = digits.compactMap { $0.wholeNumberValue }
        guard d.count == digits.count else { return false }
        switch d.count {
        case 8 where digits.count == 8:
            // EAN-8, or UPC-E (number system + 6 + check): try EAN-8 first, then UPC-E.
            return mod10(d) || (expandUPCE(d).map(mod10) ?? false)
        case 12, 13, 14:
            return mod10(d)
        default:
            return false
        }
    }

    /// Weights 3,1 from the right (excluding the check digit).
    static func mod10(_ d: [Int]) -> Bool {
        guard let check = d.last else { return false }
        var sum = 0
        for (i, v) in d.dropLast().reversed().enumerated() { sum += v * (i % 2 == 0 ? 3 : 1) }
        return (10 - sum % 10) % 10 == check
    }

    /// UPC-E (8 digits incl. number system and check) → UPC-A digits, or nil.
    static func expandUPCE(_ d: [Int]) -> [Int]? {
        guard d.count == 8, d[0] == 0 || d[0] == 1 else { return nil }
        let ns = d[0], m = Array(d[1...6]), check = d[7]
        let body: [Int]
        switch m[5] {
        case 0, 1, 2: body = [m[0], m[1], m[5], 0, 0, 0, 0, m[2], m[3], m[4]]
        case 3: body = [m[0], m[1], m[2], 0, 0, 0, 0, 0, m[3], m[4]]
        case 4: body = [m[0], m[1], m[2], m[3], 0, 0, 0, 0, 0, m[4]]
        default: body = [m[0], m[1], m[2], m[3], m[4], 0, 0, 0, 0, m[5]]
        }
        return [ns] + body + [check]
    }
}
