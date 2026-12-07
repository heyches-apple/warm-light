@preconcurrency import AVFoundation
import ScreenLightCore
import UIKit

/// Live `CameraDriver`: the sole owner of the rear wide camera, its torch and the one capture
/// session (DECISIONS D-16, D-17). All AVFoundation work runs on `CaptureWorker`'s serial queue;
/// results come back to the main actor as `CameraEvent`s in order.
///
/// Torch-only use never configures or starts the session (no camera permission is requested by
/// the app for the torch). Inspection uses one session with a photo output and a movie output;
/// freeze and recognition stills come from the photo output and stay in memory.
@MainActor
final class CaptureService: CameraDriver {
    let capabilities: CameraCapabilities
    var onEvent: ((CameraEvent) -> Void)?
    private let worker: CaptureWorker
    private let media: MediaStore
    /// Registered by the preview view; used to convert tap points for focus.
    weak var previewLayer: AVCaptureVideoPreviewLayer?
    /// The preview is drawn mirrored (user preference); tap points are flipped back for focus.
    var previewMirrored = false

    var session: AVCaptureSession { worker.session }

    init(media: MediaStore) {
        self.media = media
        let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        capabilities = CaptureService.probe(device)
        worker = CaptureWorker(device: device)
        worker.emit = { [weak self] event in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.onEvent?(event) } }
        }
        worker.deliverStill = { [weak self] id, purpose, data in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.media.storeStill(id: id, data: data, purpose: purpose)
                    self.onEvent?(.stillCaptured(id, purpose))
                }
            }
        }
    }

    /// Hardware probe without any permission prompt.
    static func probe(_ d: AVCaptureDevice?) -> CameraCapabilities {
        guard let d else { return .none }
        var qualities: [VideoQuality] = []
        if d.supportsSessionPreset(.hd1280x720) { qualities.append(.hd720) }
        if d.supportsSessionPreset(.hd1920x1080) { qualities.append(.hd1080) }
        if d.supportsSessionPreset(.hd4K3840x2160) { qualities.append(.uhd4K) }
        return CameraCapabilities(
            hasRearCamera: true,
            hasTorch: d.hasTorch && d.isTorchModeSupported(.on),
            minZoom: Double(d.minAvailableVideoZoomFactor),
            maxZoom: min(Double(d.activeFormat.videoMaxZoomFactor), ZoomMapping.policyMaxZoom),
            minExposureBias: Double(d.minExposureTargetBias),
            maxExposureBias: Double(d.maxExposureTargetBias),
            supportsFocusPoint: d.isFocusPointOfInterestSupported,
            supportsFocusLock: d.isFocusModeSupported(.locked),
            supportsExposureLock: d.isExposureModeSupported(.locked),
            videoQualities: qualities)
    }

    // MARK: Permissions

    private static func map(_ s: AVAuthorizationStatus) -> Authorization {
        switch s {
        case .authorized: return .authorized
        case .notDetermined: return .notDetermined
        default: return .denied
        }
    }

    var cameraAuthorization: Authorization { Self.map(AVCaptureDevice.authorizationStatus(for: .video)) }
    var microphoneAuthorization: Authorization { Self.map(AVCaptureDevice.authorizationStatus(for: .audio)) }

    func requestCameraAccess(_ completion: @escaping @MainActor (Bool) -> Void) {
        // @Sendable: called on an arbitrary queue; without it Swift 6 infers @MainActor and traps.
        AVCaptureDevice.requestAccess(for: .video) { @Sendable granted in
            DispatchQueue.main.async { MainActor.assumeIsolated { completion(granted) } }
        }
    }

    func requestMicrophoneAccess(_ completion: @escaping @MainActor (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { @Sendable granted in
            DispatchQueue.main.async { MainActor.assumeIsolated { completion(granted) } }
        }
    }

    // MARK: Commands

    func setTorch(level: Double?) { worker.setTorch(level) }
    func startSession(quality: VideoQuality, audio: Bool) { worker.start(quality: quality, audio: audio) }
    func stopSession() { worker.stop() }
    func reconfigure(quality: VideoQuality, audio: Bool) { worker.reconfigure(quality: quality, audio: audio) }
    func setZoom(_ factor: Double) { worker.setZoom(factor) }
    func setFocusExposureLocked(_ locked: Bool) { worker.setLocked(locked) }
    func setExposureBias(_ ev: Double) { worker.setExposureBias(ev) }
    func captureStill(id: UUID, purpose: StillPurpose) { worker.captureStill(id: id, purpose: purpose) }
    func stopRecording() { worker.stopRecording() }

    func startRecording(id: UUID, audio: Bool) {
        worker.startRecording(id: id, url: MediaStore.movieURL(for: id), audio: audio)
    }

    func focus(atViewPoint point: Point) {
        let width = previewLayer?.bounds.width ?? 0
        let cg = CGPoint(x: previewMirrored ? width - point.x : point.x, y: point.y)
        let devicePoint = previewLayer?.captureDevicePointConverted(fromLayerPoint: cg) ?? CGPoint(x: 0.5, y: 0.5)
        worker.focus(at: devicePoint)
    }

    /// Interface orientation for preview and captured media.
    func setInterfaceOrientation(_ o: UIInterfaceOrientation) {
        worker.setRotation(CaptureRotation(o))
    }
}

/// Interface orientation → capture rotation. UIInterfaceOrientation and AVCaptureVideoOrientation
/// share the same naming (home button side); angles follow AVCaptureDeviceRotationCoordinator.
struct CaptureRotation: Sendable, Equatable {
    let angle: CGFloat
    let orientation: AVCaptureVideoOrientation

    init(_ o: UIInterfaceOrientation) {
        switch o {
        case .landscapeRight: angle = 0; orientation = .landscapeRight
        case .landscapeLeft: angle = 180; orientation = .landscapeLeft
        case .portraitUpsideDown: angle = 270; orientation = .portraitUpsideDown
        default: angle = 90; orientation = .portrait
        }
    }

    func apply(to connection: AVCaptureConnection) {
        if #available(iOS 17.0, *) {
            if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
        } else if connection.isVideoOrientationSupported {
            connection.videoOrientation = orientation
        }
    }
}

/// All AVFoundation state, confined to `queue`.
final class CaptureWorker: NSObject, @unchecked Sendable, AVCaptureFileOutputRecordingDelegate {
    let session = AVCaptureSession()
    var emit: (@Sendable (CameraEvent) -> Void)?
    var deliverStill: (@Sendable (UUID, StillPurpose, Data) -> Void)?

    private let queue = DispatchQueue(label: "screenlight.capture", qos: .userInitiated)
    private let device: AVCaptureDevice?
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private let photoOutput = AVCapturePhotoOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private var wantRunning = false
    private var torchRequest: Double?
    private var torchApplyScheduled = false
    private var zoomRequest: Double?
    private var zoomApplyScheduled = false
    private var rotation = CaptureRotation(.portrait)
    private var photoDelegates: [Int64: PhotoDelegate] = [:]
    private var recordingID: UUID?
    private var stopSessionAfterRecording = false
    private var observers: [NSObjectProtocol] = []
    private var torchObservations: [NSKeyValueObservation] = []
    private var restartedAfterReset = false

    /// Refuse to start recording below this free space; AVFoundation stops at `minFreeDiskSpaceLimit`.
    static let minimumFreeBytesToStart: Int64 = 300_000_000
    static let recordingFreeSpaceFloor: Int64 = 100_000_000

    init(device: AVCaptureDevice?) {
        self.device = device
        super.init()
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil) { [weak self] note in
            let raw = (note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? NSNumber)?.intValue
            self?.emit?(.sessionInterrupted(CaptureWorker.interruption(raw)))
        })
        observers.append(nc.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: nil) { [weak self] _ in
            self?.emit?(.sessionInterruptionEnded)
        })
        // Both running notifications are reported from the queue with the *current* state, so a
        // late start notification can never contradict a stop that already happened.
        observers.append(nc.addObserver(forName: AVCaptureSession.didStartRunningNotification, object: session, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async { [self] in emit?(.sessionRunning(session.isRunning)); applyTorch() }
        })
        observers.append(nc.addObserver(forName: AVCaptureSession.didStopRunningNotification, object: session, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async { [self] in emit?(.sessionRunning(session.isRunning)) }
        })
        observers.append(nc.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { [weak self] note in
            let error = note.userInfo?[AVCaptureSessionErrorKey] as? NSError
            guard let self else { return }
            self.queue.async { [self] in handleRuntimeError(error) }
        })
        // The OS makes the torch unavailable when the device is too hot; report it.
        if let device {
            let report: @Sendable () -> Void = { [weak self] in
                guard let self else { return }
                self.queue.async { [self] in reportTorch() }
            }
            torchObservations = [
                device.observe(\.isTorchAvailable, options: [.new]) { _, _ in report() },
                device.observe(\.isTorchActive, options: [.new]) { _, _ in report() },
                device.observe(\.torchLevel, options: [.new]) { _, _ in report() }
            ]
        }
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    static func interruption(_ raw: Int?) -> CameraInterruption {
        guard let raw, let reason = AVCaptureSession.InterruptionReason(rawValue: raw) else { return .other }
        switch reason {
        case .videoDeviceNotAvailableInBackground: return .background
        case .audioDeviceInUseByAnotherClient: return .audioInUse
        case .videoDeviceInUseByAnotherClient: return .inUseByAnotherApp
        case .videoDeviceNotAvailableWithMultipleForegroundApps: return .multitasking
        case .videoDeviceNotAvailableDueToSystemPressure: return .systemPressure
        default: return .other
        }
    }

    // MARK: Session

    func start(quality: VideoQuality, audio: Bool) {
        queue.async { [self] in
            wantRunning = true
            restartedAfterReset = false
            stopSessionAfterRecording = false        // a stop requested earlier is superseded
            guard configure(quality: quality, audio: audio, resetDefaults: true) else { return }
            if !session.isRunning { session.startRunning() }
            if !session.isRunning, wantRunning { emit?(.sessionRunning(false)) }
        }
    }

    func stop() {
        queue.async { [self] in
            wantRunning = false
            if movieOutput.isRecording {
                stopSessionAfterRecording = true      // finalise the movie first
                movieOutput.stopRecording()
                return
            }
            stopRunningNow()
        }
    }

    private func stopRunningNow() {
        if session.isRunning { session.stopRunning() }
        // The torch request outlives the session (inspection → torch keeps it lit).
        applyTorch()
    }

    func reconfigure(quality: VideoQuality, audio: Bool) {
        queue.async { [self] in
            guard wantRunning, !movieOutput.isRecording else { return }
            _ = configure(quality: quality, audio: audio, resetDefaults: false)   // keep zoom/focus/exposure
            applyTorch()
        }
    }

    /// Idempotent configuration. Returns false (and reports) if the camera cannot be used.
    private func configure(quality: VideoQuality, audio: Bool, resetDefaults: Bool) -> Bool {
        guard let device else { emit?(.sessionFailed("No rear camera is available.")); return false }
        guard configureGraph(device: device, quality: quality, audio: audio) else { return false }
        // After commit, `activeFormat` reflects the new preset: only now pick photo dimensions it
        // supports (setting them from the outgoing format can raise an exception).
        session.beginConfiguration()
        let dims = device.activeFormat.supportedMaxPhotoDimensions
        if let best = dims.max(by: { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }) {
            photoOutput.maxPhotoDimensions = best
        }
        session.commitConfiguration()
        if resetDefaults { resetDeviceDefaults(device) }
        return true
    }

    private func configureGraph(device: AVCaptureDevice, quality: VideoQuality, audio: Bool) -> Bool {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if videoInput == nil {
            do {
                let input = try AVCaptureDeviceInput(device: device)
                guard session.canAddInput(input) else { emit?(.sessionFailed("The camera could not be started.")); return false }
                session.addInput(input)
                videoInput = input
            } catch {
                emit?(.sessionFailed("The camera could not be started."))
                return false
            }
        }
        let preset: AVCaptureSession.Preset
        switch quality {
        case .hd720: preset = .hd1280x720
        case .hd1080: preset = .hd1920x1080
        case .uhd4K: preset = .hd4K3840x2160
        }
        session.sessionPreset = session.canSetSessionPreset(preset) ? preset : .high
        if !session.outputs.contains(photoOutput), session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
            photoOutput.maxPhotoQualityPrioritization = .balanced
        }
        if !session.outputs.contains(movieOutput), session.canAddOutput(movieOutput) {
            session.addOutput(movieOutput)
        }
        // Sound only when the user enabled it and the microphone is authorised (V04).
        if audio, audioInput == nil, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
           let mic = AVCaptureDevice.default(for: .audio), let input = try? AVCaptureDeviceInput(device: mic),
           session.canAddInput(input) {
            session.addInput(input)
            audioInput = input
        } else if !audio, let input = audioInput {
            session.removeInput(input)
            audioInput = nil
        }
        return true
    }

    private func resetDeviceDefaults(_ d: AVCaptureDevice) {
        guard (try? d.lockForConfiguration()) != nil else { return }
        defer { d.unlockForConfiguration() }
        d.videoZoomFactor = max(d.minAvailableVideoZoomFactor, 1)
        if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }
        if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure }
        d.setExposureTargetBias(0, completionHandler: nil)
    }

    private func handleRuntimeError(_ error: NSError?) {
        if error?.code == AVError.mediaServicesWereReset.rawValue, wantRunning, !restartedAfterReset {
            restartedAfterReset = true
            session.startRunning()
            return
        }
        emit?(.sessionFailed("The camera stopped unexpectedly. Try again."))
    }

    // MARK: Torch (coalesced: only the latest request is applied)

    func setTorch(_ level: Double?) {
        queue.async { [self] in
            torchRequest = level
            guard !torchApplyScheduled else { return }
            torchApplyScheduled = true
            queue.async { [self] in
                torchApplyScheduled = false
                applyTorch()
            }
        }
    }

    private func applyTorch() {
        guard let device, device.hasTorch else { emit?(.torchChanged(effectiveLevel: nil, available: false)); return }
        do { try device.lockForConfiguration() } catch {
            emit?(.torchFailed("The torch could not be controlled right now."))
            return
        }
        if let level = torchRequest {
            if device.isTorchAvailable {
                do { try device.setTorchModeOn(level: Float(min(max(level, 0.01), 1))) } catch {
                    emit?(.torchFailed("The torch is limited right now (the device may be hot)."))
                }
            }
        } else if device.torchMode != .off, device.isTorchModeSupported(.off) {
            device.torchMode = .off
        }
        device.unlockForConfiguration()
        reportTorch()
    }

    private func reportTorch() {
        guard let device else { return }
        let on = device.torchMode == .on && device.isTorchActive
        emit?(.torchChanged(effectiveLevel: on ? Double(device.torchLevel) : nil, available: device.isTorchAvailable))
    }

    // MARK: Camera controls

    func setZoom(_ factor: Double) {
        queue.async { [self] in
            zoomRequest = factor
            guard !zoomApplyScheduled else { return }
            zoomApplyScheduled = true
            queue.async { [self] in
                zoomApplyScheduled = false
                guard let device, let z = zoomRequest, (try? device.lockForConfiguration()) != nil else { return }
                let hi = min(device.activeFormat.videoMaxZoomFactor, CGFloat(ZoomMapping.policyMaxZoom))
                device.videoZoomFactor = min(max(CGFloat(z), device.minAvailableVideoZoomFactor), hi)
                device.unlockForConfiguration()
            }
        }
    }

    /// Focus and expose at a device point (0...1), continuous modes (unlocks any lock).
    func focus(at p: CGPoint) {
        queue.async { [self] in
            guard let device, (try? device.lockForConfiguration()) != nil else { return }
            defer { device.unlockForConfiguration() }
            if device.isFocusPointOfInterestSupported {
                device.focusPointOfInterest = p
                device.focusMode = device.isFocusModeSupported(.continuousAutoFocus) ? .continuousAutoFocus : .autoFocus
            }
            if device.isExposurePointOfInterestSupported {
                device.exposurePointOfInterest = p
                if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            }
        }
    }

    func setLocked(_ locked: Bool) {
        queue.async { [self] in
            guard let device, (try? device.lockForConfiguration()) != nil else { return }
            defer { device.unlockForConfiguration() }
            let focus: AVCaptureDevice.FocusMode = locked ? .locked : .continuousAutoFocus
            let exposure: AVCaptureDevice.ExposureMode = locked ? .locked : .continuousAutoExposure
            if device.isFocusModeSupported(focus) { device.focusMode = focus }
            if device.isExposureModeSupported(exposure) { device.exposureMode = exposure }
        }
    }

    func setExposureBias(_ ev: Double) {
        queue.async { [self] in
            guard let device, (try? device.lockForConfiguration()) != nil else { return }
            let v = min(max(Float(ev), device.minExposureTargetBias), device.maxExposureTargetBias)
            device.setExposureTargetBias(v, completionHandler: nil)
            device.unlockForConfiguration()
        }
    }

    func setRotation(_ r: CaptureRotation) {
        queue.async { [self] in rotation = r }
    }

    // MARK: Stills

    func captureStill(id: UUID, purpose: StillPurpose) {
        queue.async { [self] in
            guard session.isRunning, session.outputs.contains(photoOutput) else {
                emit?(.stillFailed(id, "the camera is not running"))
                return
            }
            let settings: AVCapturePhotoSettings
            if photoOutput.availablePhotoCodecTypes.contains(.jpeg) {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            } else {
                settings = AVCapturePhotoSettings()
            }
            // Continuous light only: never the photographic flash (ACCEPTANCE P02). The torch
            // stays as requested; whether hardware holds it during capture is a device check (P03).
            if photoOutput.supportedFlashModes.contains(.off) { settings.flashMode = .off }
            settings.maxPhotoDimensions = photoOutput.maxPhotoDimensions   // always ≤ the output's limit
            let wanted: AVCapturePhotoOutput.QualityPrioritization = purpose == .save ? .balanced : .speed
            settings.photoQualityPrioritization = wanted.rawValue <= photoOutput.maxPhotoQualityPrioritization.rawValue ? wanted : .speed
            if let c = photoOutput.connection(with: .video) { rotation.apply(to: c) }
            let uid = settings.uniqueID
            let delegate = PhotoDelegate { [weak self] data, error in
                guard let self else { return }
                self.queue.async { [self] in
                    photoDelegates[uid] = nil
                    if let data { deliverStill?(id, purpose, data) }
                    else { emit?(.stillFailed(id, error ?? "no image data")) }
                }
            }
            photoDelegates[uid] = delegate
            photoOutput.capturePhoto(with: settings, delegate: delegate)
        }
    }

    // MARK: Recording

    func startRecording(id: UUID, url: URL, audio: Bool) {
        queue.async { [self] in
            guard session.isRunning, !movieOutput.isRecording, session.outputs.contains(movieOutput) else {
                emit?(.recordingFinished(id, .failed("the camera is not ready")))
                return
            }
            if let free = CaptureWorker.freeSpace(at: url), free < CaptureWorker.minimumFreeBytesToStart {
                emit?(.recordingFinished(id, .failed("there is not enough free storage")))
                return
            }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: url)
            movieOutput.minFreeDiskSpaceLimit = CaptureWorker.recordingFreeSpaceFloor
            if let c = movieOutput.connection(with: .video) {
                rotation.apply(to: c)
                if c.isVideoStabilizationSupported { c.preferredVideoStabilizationMode = .auto }
            }
            recordingID = id
            movieOutput.startRecording(to: url, recordingDelegate: self)
        }
    }

    func stopRecording() {
        queue.async { [self] in
            if movieOutput.isRecording { movieOutput.stopRecording() }
        }
    }

    static func freeSpace(at url: URL) -> Int64? {
        let dir = url.deletingLastPathComponent()
        let probe = FileManager.default.fileExists(atPath: dir.path) ? dir : dir.deletingLastPathComponent()
        let values = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        queue.async { [self] in
            if let id = recordingID { emit?(.recordingStarted(id)) }
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        let outcome = CaptureWorker.outcome(error)
        if case .failed = outcome { try? FileManager.default.removeItem(at: outputFileURL) }
        queue.async { [self] in
            if let id = recordingID { emit?(.recordingFinished(id, outcome)) }
            recordingID = nil
            if stopSessionAfterRecording {
                stopSessionAfterRecording = false
                if !wantRunning { stopRunningNow() }   // a newer start() keeps the session running
            }
        }
    }

    /// AVFoundation reports interrupted-but-usable recordings as errors with
    /// AVErrorRecordingSuccessfullyFinishedKey = true (ACCEPTANCE V07).
    static func outcome(_ error: Error?) -> RecordingOutcome {
        guard let error = error as NSError? else { return .complete }
        let usable = (error.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool) ?? false
        let reason: String
        switch AVError.Code(rawValue: error.code) {
        case .diskFull?: reason = "storage is full"
        case .maximumDurationReached?, .maximumFileSizeReached?: reason = "the maximum length was reached"
        case .sessionWasInterrupted?: reason = "the camera was interrupted"
        case .deviceWasDisconnected?: reason = "the camera became unavailable"
        default: reason = error.localizedDescription
        }
        return usable ? .interrupted(reason) : .failed(reason)
    }
}

/// One per capture; keeps itself alive through `CaptureWorker.photoDelegates`. Reports exactly
/// once: the processed photo, or — if processing never delivered — the end-of-capture error.
final class PhotoDelegate: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private let done: @Sendable (Data?, String?) -> Void
    private let lock = NSLock()
    private var reported = false

    init(done: @escaping @Sendable (Data?, String?) -> Void) { self.done = done }

    private func report(_ data: Data?, _ error: String?) {
        lock.lock()
        let first = !reported
        reported = true
        lock.unlock()
        if first { done(data, error) }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error { report(nil, error.localizedDescription); return }
        let data = photo.fileDataRepresentation()
        report(data, data == nil ? "no image data" : nil)
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        report(nil, error?.localizedDescription ?? "the photo could not be processed")
    }
}
