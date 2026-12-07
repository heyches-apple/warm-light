import ScreenLightCore
import UIKit
@preconcurrency import Vision

/// Live `RecognitionDriver`: Apple Vision, entirely on device (DECISIONS D-18). iOS 16-compatible
/// `VNRecognizeTextRequest` / `VNDetectBarcodesRequest` only — no VisionKit live scanner (it
/// excludes the iPhone 8), no network, no continuous per-frame analysis.
@MainActor
final class Recognizer: RecognitionDriver {
    private let media: MediaStore
    private let queue = DispatchQueue(label: "screenlight.recognition", qos: .userInitiated)
    /// Bumped on every request and on cancel; stale completions are dropped.
    private var generation = 0
    private let inFlight = InFlight()

    /// Preferred recognition languages, filtered by what the OS supports.
    nonisolated static let preferredLanguages = ["en-US", "es-ES"]

    init(media: MediaStore) { self.media = media }

    func recognizeText(stillID: UUID, completion: @escaping @MainActor (Result<TextRecognitionResult, RecognitionError>) -> Void) {
        guard let (image, orientation) = media.visionImage(for: stillID) else {
            completion(.failure(RecognitionError("The image is no longer available. Freeze a new frame and try again.")))
            return
        }
        generation += 1
        let gen = generation
        let inFlight = self.inFlight
        queue.async {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            // Identifiers (serials, model numbers) must not be "corrected" into words (R04).
            request.usesLanguageCorrection = false
            if let supported = try? request.supportedRecognitionLanguages() {
                let langs = Recognizer.preferredLanguages.filter(supported.contains)
                if !langs.isEmpty { request.recognitionLanguages = langs }
            }
            inFlight.set(request)
            let handler = VNImageRequestHandler(cgImage: image, orientation: orientation, options: [:])
            let result: Result<TextRecognitionResult, RecognitionError>
            do {
                try handler.perform([request])
                let lines: [RecognizedLine] = (request.results ?? []).compactMap { obs in
                    let candidates = obs.topCandidates(3)
                    guard let best = candidates.first else { return nil }
                    let b = obs.boundingBox
                    return RecognizedLine(text: best.string, confidence: Double(best.confidence),
                                          alternatives: candidates.dropFirst().map(\.string),
                                          box: NormalizedRect(x: b.origin.x, y: b.origin.y, width: b.width, height: b.height))
                }
                result = .success(TextRecognitionResult(lines: lines))
            } catch {
                result = .failure(RecognitionError("Text recognition failed. Try again with more light or a steadier frame."))
            }
            inFlight.set(nil)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { [weak self] in
                    guard let self, self.generation == gen else { return }
                    completion(result)
                }
            }
        }
    }

    func detectCodes(stillID: UUID, completion: @escaping @MainActor (Result<[DecodedCode], RecognitionError>) -> Void) {
        guard let (image, orientation) = media.visionImage(for: stillID) else {
            completion(.failure(RecognitionError("The image is no longer available. Freeze a new frame and try again.")))
            return
        }
        generation += 1
        let gen = generation
        let inFlight = self.inFlight
        queue.async {
            let request = VNDetectBarcodesRequest()
            let wanted: [VNBarcodeSymbology] = [.qr, .dataMatrix, .ean8, .ean13, .upce, .code128,
                                                .code39, .code39Checksum, .code39FullASCII, .code39FullASCIIChecksum]
            if let supported = try? request.supportedSymbologies() {
                request.symbologies = wanted.filter(supported.contains)
            }
            inFlight.set(request)
            let handler = VNImageRequestHandler(cgImage: image, orientation: orientation, options: [:])
            let result: Result<[DecodedCode], RecognitionError>
            do {
                try handler.perform([request])
                let observations = request.results ?? []
                let readable = observations.compactMap { obs -> (Symbology, String)? in
                    guard let payload = obs.payloadStringValue else { return nil }
                    return (Recognizer.symbology(obs.symbology), payload)
                }
                if readable.isEmpty, !observations.isEmpty {
                    result = .failure(RecognitionError("A code was found, but its content is not text and can't be shown."))
                } else {
                    result = .success(DecodedCode.unique(readable))
                }
            } catch {
                result = .failure(RecognitionError("Code recognition failed. Try again with the code filling more of the frame."))
            }
            inFlight.set(nil)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { [weak self] in
                    guard let self, self.generation == gen else { return }
                    completion(result)
                }
            }
        }
    }

    func cancelAll() {
        generation += 1
        inFlight.cancel()
    }

    nonisolated static func symbology(_ s: VNBarcodeSymbology) -> Symbology {
        switch s {
        case .qr: return .qr
        case .dataMatrix: return .dataMatrix
        case .ean8: return .ean8
        case .ean13: return .ean13
        case .upce: return .upce
        case .code128: return .code128
        case .code39, .code39Checksum, .code39FullASCII, .code39FullASCIIChecksum: return .code39
        default: return .other
        }
    }
}

/// The request currently running on the recognition queue, cancellable from the main actor.
private final class InFlight: @unchecked Sendable {
    private let lock = NSLock()
    private var request: VNRequest?
    func set(_ r: VNRequest?) { lock.lock(); request = r; lock.unlock() }
    func cancel() { lock.lock(); request?.cancel(); lock.unlock() }
}
