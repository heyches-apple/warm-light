import Foundation

// Native seams for the secondary tools (DECISIONS D-16). Live implementations live in
// App/ScreenLight/Platform/ (CaptureService, MediaStore, Recognizer); tests use fakes.
// Commands are fire-and-forget; results come back as events on the main actor.

/// Sole owner of the rear camera device, its torch and the capture session.
@MainActor
public protocol CameraDriver: AnyObject {
    /// Static hardware probe. Must not trigger any permission prompt.
    var capabilities: CameraCapabilities { get }
    var cameraAuthorization: Authorization { get }
    var microphoneAuthorization: Authorization { get }
    func requestCameraAccess(_ completion: @escaping @MainActor (Bool) -> Void)
    func requestMicrophoneAccess(_ completion: @escaping @MainActor (Bool) -> Void)

    /// nil turns the torch off. Works with or without a running session; the driver re-applies
    /// the latest request after a session starts. Coalesces rapid requests.
    func setTorch(level: Double?)
    func startSession(quality: VideoQuality, audio: Bool)
    func stopSession()
    /// Applies quality/audio to a running session (never during recording).
    func reconfigure(quality: VideoQuality, audio: Bool)
    func setZoom(_ factor: Double)
    /// Point in the preview view's coordinate space; the driver converts it for the device.
    func focus(atViewPoint point: Point)
    func setFocusExposureLocked(_ locked: Bool)
    func setExposureBias(_ ev: Double)
    func captureStill(id: UUID, purpose: StillPurpose)
    func startRecording(id: UUID, audio: Bool)
    func stopRecording()
}

/// Holds captured media until it is saved to Apple Photos or explicitly discarded.
@MainActor
public protocol MediaDriver: AnyObject {
    /// Saves the item with this id (photo data or movie file) to Photos, requesting add-only
    /// permission if needed. On success the local copy is removed.
    func save(id: UUID, kind: MediaKind, completion: @escaping @MainActor (MediaSaveResult) -> Void)
    /// Deletes the local copy. Never called for an item the user has not chosen to discard
    /// unless it was a transient (freeze) still.
    func discard(id: UUID)
    /// Items left over from an earlier run (saving failed, app ended): offered again, never deleted.
    func pendingItems() -> [(UUID, MediaKind)]
}

/// On-device recognition (Vision). Must not use the network.
@MainActor
public protocol RecognitionDriver: AnyObject {
    func recognizeText(stillID: UUID, completion: @escaping @MainActor (Result<TextRecognitionResult, RecognitionError>) -> Void)
    func detectCodes(stillID: UUID, completion: @escaping @MainActor (Result<[DecodedCode], RecognitionError>) -> Void)
    func cancelAll()
}

public struct RecognitionError: Error, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
}
