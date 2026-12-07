import Foundation
@testable import ScreenLightCore

/// Records every hardware command; tests deliver results with `controller.tools.handle(_:)`.
@MainActor
final class FakeCameraDriver: CameraDriver {
    var capabilities: CameraCapabilities
    var cameraAuthorization: Authorization
    var microphoneAuthorization: Authorization
    /// What the user answers when a permission prompt appears.
    var grantCamera = true
    var grantMicrophone = true

    private(set) var cameraRequests = 0
    private(set) var microphoneRequests = 0
    private(set) var torchRequests: [Double?] = []
    private(set) var sessionStarts: [(VideoQuality, Bool)] = []
    private(set) var sessionStops = 0
    private(set) var reconfigurations: [(VideoQuality, Bool)] = []
    private(set) var zooms: [Double] = []
    private(set) var focusPoints: [Point] = []
    private(set) var lockChanges: [Bool] = []
    private(set) var exposureBiases: [Double] = []
    private(set) var stills: [(UUID, StillPurpose)] = []
    private(set) var recordingStarts: [(UUID, Bool)] = []
    private(set) var recordingStops = 0

    init(capabilities: CameraCapabilities = FakeCameraDriver.iPhone,
         camera: Authorization = .notDetermined, microphone: Authorization = .notDetermined) {
        self.capabilities = capabilities
        self.cameraAuthorization = camera
        self.microphoneAuthorization = microphone
    }

    static let iPhone = CameraCapabilities(hasRearCamera: true, hasTorch: true, minZoom: 1, maxZoom: 10,
                                           minExposureBias: -8, maxExposureBias: 8,
                                           supportsFocusPoint: true, supportsFocusLock: true,
                                           supportsExposureLock: true, videoQualities: [.hd720, .hd1080, .uhd4K])
    static let iPadNoTorch = CameraCapabilities(hasRearCamera: true, hasTorch: false, minZoom: 1, maxZoom: 5,
                                                supportsFocusPoint: true, videoQualities: [.hd720, .hd1080])

    var lastTorch: Double?? { torchRequests.last }
    var torchIsLit: Bool { (torchRequests.last ?? nil) != nil }

    func requestCameraAccess(_ completion: @escaping @MainActor (Bool) -> Void) {
        cameraRequests += 1
        cameraAuthorization = grantCamera ? .authorized : .denied
        completion(grantCamera)
    }
    func requestMicrophoneAccess(_ completion: @escaping @MainActor (Bool) -> Void) {
        microphoneRequests += 1
        microphoneAuthorization = grantMicrophone ? .authorized : .denied
        completion(grantMicrophone)
    }
    func setTorch(level: Double?) { torchRequests.append(level) }
    func startSession(quality: VideoQuality, audio: Bool) { sessionStarts.append((quality, audio)) }
    func stopSession() { sessionStops += 1 }
    func reconfigure(quality: VideoQuality, audio: Bool) { reconfigurations.append((quality, audio)) }
    func setZoom(_ factor: Double) { zooms.append(factor) }
    func focus(atViewPoint point: Point) { focusPoints.append(point) }
    func setFocusExposureLocked(_ locked: Bool) { lockChanges.append(locked) }
    func setExposureBias(_ ev: Double) { exposureBiases.append(ev) }
    func captureStill(id: UUID, purpose: StillPurpose) { stills.append((id, purpose)) }
    func startRecording(id: UUID, audio: Bool) { recordingStarts.append((id, audio)) }
    func stopRecording() { recordingStops += 1 }
}

@MainActor
final class FakeMediaDriver: MediaDriver {
    var nextResult: MediaSaveResult = .saved
    var pending: [(UUID, MediaKind)] = []
    private(set) var saves: [(UUID, MediaKind)] = []
    private(set) var discards: [UUID] = []
    /// Completions held back when `deferCompletion` is true.
    var deferCompletion = false
    private var held: [@MainActor (MediaSaveResult) -> Void] = []

    func save(id: UUID, kind: MediaKind, completion: @escaping @MainActor (MediaSaveResult) -> Void) {
        saves.append((id, kind))
        if deferCompletion { held.append(completion) } else { completion(nextResult) }
    }
    func completeHeld(_ result: MediaSaveResult) { let h = held; held.removeAll(); h.forEach { $0(result) } }
    func discard(id: UUID) { discards.append(id) }
    func pendingItems() -> [(UUID, MediaKind)] { pending }
}

@MainActor
final class FakeRecognizer: RecognitionDriver {
    var textResult: Result<TextRecognitionResult, RecognitionError> = .success(TextRecognitionResult(lines: []))
    var codesResult: Result<[DecodedCode], RecognitionError> = .success([])
    var deferCompletion = false
    private(set) var textRequests: [UUID] = []
    private(set) var codeRequests: [UUID] = []
    private(set) var cancels = 0
    private var heldText: (@MainActor (Result<TextRecognitionResult, RecognitionError>) -> Void)?

    func recognizeText(stillID: UUID, completion: @escaping @MainActor (Result<TextRecognitionResult, RecognitionError>) -> Void) {
        textRequests.append(stillID)
        if deferCompletion { heldText = completion } else { completion(textResult) }
    }
    func detectCodes(stillID: UUID, completion: @escaping @MainActor (Result<[DecodedCode], RecognitionError>) -> Void) {
        codeRequests.append(stillID)
        completion(codesResult)
    }
    func completeHeldText() { heldText?(textResult); heldText = nil }
    func cancelAll() { cancels += 1 }
}
