import Foundation

// Drivers for hosts without camera hardware (tests, previews, macOS). They report no
// capabilities, so the tools are simply not offered.

@MainActor
public final class UnavailableCameraDriver: CameraDriver {
    public init() {}
    public var capabilities: CameraCapabilities { .none }
    public var cameraAuthorization: Authorization { .denied }
    public var microphoneAuthorization: Authorization { .denied }
    public func requestCameraAccess(_ completion: @escaping @MainActor (Bool) -> Void) { completion(false) }
    public func requestMicrophoneAccess(_ completion: @escaping @MainActor (Bool) -> Void) { completion(false) }
    public func setTorch(level: Double?) {}
    public func startSession(quality: VideoQuality, audio: Bool) {}
    public func stopSession() {}
    public func reconfigure(quality: VideoQuality, audio: Bool) {}
    public func setZoom(_ factor: Double) {}
    public func focus(atViewPoint point: Point) {}
    public func setFocusExposureLocked(_ locked: Bool) {}
    public func setExposureBias(_ ev: Double) {}
    public func captureStill(id: UUID, purpose: StillPurpose) {}
    public func startRecording(id: UUID, audio: Bool) {}
    public func stopRecording() {}
}

@MainActor
public final class NullMediaDriver: MediaDriver {
    public init() {}
    public func save(id: UUID, kind: MediaKind, completion: @escaping @MainActor (MediaSaveResult) -> Void) {
        completion(.failed("Saving is not available on this device."))
    }
    public func discard(id: UUID) {}
    public func pendingItems() -> [(UUID, MediaKind)] { [] }
}

@MainActor
public final class NullRecognitionDriver: RecognitionDriver {
    public init() {}
    public func recognizeText(stillID: UUID, completion: @escaping @MainActor (Result<TextRecognitionResult, RecognitionError>) -> Void) {
        completion(.failure(RecognitionError("Recognition is not available.")))
    }
    public func detectCodes(stillID: UUID, completion: @escaping @MainActor (Result<[DecodedCode], RecognitionError>) -> Void) {
        completion(.failure(RecognitionError("Recognition is not available.")))
    }
    public func cancelAll() {}
}
