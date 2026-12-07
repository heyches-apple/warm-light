import Combine
import Foundation

/// Callbacks from the tools to their owner (`LightController`, the single coordinator).
@MainActor
public protocol ToolHost: AnyObject {
    /// Mode, torch on/off or preview brightness changed: re-derive display output and keep-awake.
    func toolStateChanged()
    /// Persisted tool preferences changed: schedule a save.
    func toolPreferencesChanged()
    /// A deadline was added or removed: reschedule the wake.
    func toolDeadlinesChanged()
}

/// Sole owner of rear-torch, camera-inspection, capture and recognition *state* (DECISIONS D-16).
///
/// The native drivers are the sole writers of the hardware; this object decides what is
/// requested and when. It is owned by `LightController`, which routes gesture events and scene
/// lifecycle here while a tool mode is active. Rules enforced here:
/// - Hardware is only activated by deliberate calls (`enterTorch`, `enterInspection`,
///   `setTorchOn`, `resumeSession`), never by launch, foreground return or interruption end.
/// - Leaving a tool, backgrounding or terminating turns the torch off, finalises any recording,
///   cancels recognition and stops the camera session.
/// - Frozen frames and recognition stills are never saved unless the user explicitly saves.
/// - Captured media stays listed until saved or explicitly discarded.
@MainActor
public final class ToolController: ObservableObject {
    // MARK: Published state

    @Published public private(set) var mode: AppMode = .screenLight
    @Published public private(set) var prefs: ToolPreferences

    // Torch
    @Published public private(set) var torchOn = false
    /// Hardware readback (nil = off). May differ from the request: the LED's steps and thermal
    /// limits are the hardware's, not the app's.
    @Published public private(set) var effectiveTorchLevel: Double?
    @Published public private(set) var torchAvailable = true
    @Published public private(set) var thermal: ThermalLevel = .nominal

    // Camera
    @Published public private(set) var cameraAuthorization: Authorization
    @Published public private(set) var microphoneAuthorization: Authorization
    /// The app asked for a running session (false after backgrounding: the view offers Resume).
    @Published public private(set) var sessionRequested = false
    @Published public private(set) var sessionRunning = false
    @Published public private(set) var interruption: CameraInterruption?
    @Published public private(set) var sessionError: String?
    @Published public private(set) var zoom: Double
    @Published public private(set) var exposureBias: Double = 0
    @Published public private(set) var focusExposureLocked = false
    /// Last tap-to-focus point (view coordinates) while its indicator is visible.
    @Published public private(set) var focusIndicator: Point?
    @Published public private(set) var frozen: FrozenFrame?
    @Published public private(set) var recording: RecordingState = .idle
    @Published public private(set) var recognition: RecognitionState = .idle
    @Published public private(set) var media: [MediaItem] = []

    // Presentation
    @Published public private(set) var indicatorsVisible = false
    @Published public private(set) var notice: ToolNotice?
    /// Increments on each still captured for saving (drives a brief, dark capture cue).
    @Published public private(set) var captureCount = 0

    public let capabilities: CameraCapabilities

    // MARK: Dependencies and bookkeeping

    public weak var host: ToolHost?
    private let camera: CameraDriver
    private let mediaDriver: MediaDriver
    private let recognizer: RecognitionDriver
    private let clock: MonotonicClock
    private let doubleTapInterval: Double
    private var backgrounded = false
    private var indicatorHideAt: Double?
    private var noticeHideAt: Double?
    private var focusIndicatorHideAt: Double?
    private var pendingFocus: (point: Point, at: Double)?
    private var pendingRecognition: RecognitionKind?
    private var pinchStartZoom: Double?
    private var warnedThermal = false

    public static let noticeDuration = 3.0
    /// Minimum time revealed tool controls stay visible after the finger lifts.
    public static let controlsHold = 3.0
    public static let focusIndicatorDuration = 1.0
    public static let accessibilityTorchStep = 0.1

    public init(camera: CameraDriver, media: MediaDriver, recognizer: RecognitionDriver,
                clock: MonotonicClock, prefs: ToolPreferences, doubleTapInterval: Double) {
        self.camera = camera
        self.mediaDriver = media
        self.recognizer = recognizer
        self.clock = clock
        self.doubleTapInterval = doubleTapInterval
        self.prefs = prefs.validated()
        self.capabilities = camera.capabilities
        self.cameraAuthorization = camera.cameraAuthorization
        self.microphoneAuthorization = camera.microphoneAuthorization
        self.zoom = camera.capabilities.minZoom
        // Media left from an earlier run is offered again (never deleted silently).
        self.media = media.pendingItems().map { MediaItem(id: $0.0, kind: $0.1, state: .failed("Not saved yet")) }
    }

    // MARK: - Derived

    public var isToolActive: Bool { mode != .screenLight }
    public var torchSupported: Bool { capabilities.hasTorch }
    public var inspectionSupported: Bool { capabilities.hasRearCamera }

    /// Microphone is used only when the user enabled sound and permission is granted.
    public var audioActive: Bool { prefs.recordAudio && microphoneAuthorization == .authorized }

    public var effectiveVideoQuality: VideoQuality {
        let offered = capabilities.videoQualities
        if offered.contains(prefs.videoQuality) { return prefs.videoQuality }
        return offered.contains(.hd1080) ? .hd1080 : (offered.first ?? .hd1080)
    }

    /// The level the app is asking for (nil when off or thermally blocked).
    public var requestedTorchLevel: Double? {
        torchOn ? TorchPolicy.hardwareLevel(intensity: prefs.torchIntensity, thermal: thermal) : nil
    }

    public var recordingElapsed: Double? {
        if case let .recording(_, start) = recording { return max(0, clock.uptime - start) }
        return nil
    }

    public var isLive: Bool { mode == .inspection && frozen == nil }

    // MARK: - Mode transitions (deliberate user actions only)

    public func enterTorch() {
        guard torchSupported else { show("This device has no rear torch."); return }
        if mode == .inspection { releaseCamera() }     // keeps the torch lit: torch → inspection → torch
        mode = .torch
        if !torchOn { setTorchOn(true) }
        revealIndicators()
        host?.toolStateChanged()
    }

    public func enterInspection() {
        guard inspectionSupported else { show("This device has no rear camera."); return }
        guard mode != .inspection else { requestSession(); return }   // re-entry keeps camera state
        let from = mode
        mode = .inspection
        zoom = capabilities.minZoom
        exposureBias = 0
        focusExposureLocked = false
        // "Illuminated" inspection: light the torch when starting from the screen light; coming
        // from the torch keeps whatever the torch is doing (ACCEPTANCE I02).
        if from == .screenLight, torchSupported, !torchOn { setTorchOn(true) }
        host?.toolStateChanged()
        requestSession()
    }

    /// Returns to the primary experience and releases every secondary resource (A06, I11).
    public func returnToScreenLight() {
        guard mode != .screenLight else { return }
        releaseCamera()
        setTorchOn(false)
        mode = .screenLight
        indicatorsVisible = false
        indicatorHideAt = nil
        host?.toolStateChanged()
        host?.toolDeadlinesChanged()
    }

    /// Asks for camera access if needed, then starts the session. Also the "Resume" action.
    public func resumeSession() {
        guard mode == .inspection else { return }
        requestSession()
    }

    private func requestSession() {
        guard mode == .inspection, !backgrounded, !sessionRequested else { return }
        cameraAuthorization = camera.cameraAuthorization
        switch cameraAuthorization {
        case .authorized:
            startSession()
        case .notDetermined:
            camera.requestCameraAccess { [weak self] granted in
                guard let self else { return }
                self.cameraAuthorization = granted ? .authorized : .denied
                if granted { self.requestSession() }
            }
        case .denied:
            break                       // the view shows the recovery route (Settings)
        }
    }

    private func startSession() {
        // A recording whose finish was never reported must not block the new session; a late
        // finish event still saves the file by its id.
        if recording.isActive { recording = .idle }
        sessionRequested = true
        sessionError = nil
        camera.startSession(quality: effectiveVideoQuality, audio: audioActive)
        host?.toolStateChanged()
    }

    /// Stops recording (finalised by the driver), recognition, freeze and the session.
    /// The torch is left as is; callers decide.
    private func releaseCamera() {
        if recording.isActive { stopRecording() }
        cancelRecognition()
        unfreeze()
        pendingFocus = nil
        focusIndicator = nil
        if sessionRequested {
            camera.stopSession()
            sessionRequested = false
        }
        sessionRunning = false
        interruption = nil
    }

    // MARK: - Torch

    public func setTorchOn(_ on: Bool) {
        guard torchSupported else { return }
        if on {
            guard let level = TorchPolicy.hardwareLevel(intensity: prefs.torchIntensity, thermal: thermal) else {
                show("The torch is off because the device is too hot.")
                return
            }
            torchOn = true
            camera.setTorch(level: level)
        } else {
            guard torchOn || effectiveTorchLevel != nil else { return }
            torchOn = false
            camera.setTorch(level: nil)
        }
        host?.toolStateChanged()
    }

    public func toggleTorch() { setTorchOn(!torchOn) }

    /// Sets the requested intensity (preference). Applied immediately if the torch is on.
    public func setTorchIntensity(_ value: Double) {
        let r = ToolPreferences.torchIntensityRange
        let v = value.clamped(r.lowerBound, r.upperBound)
        guard v != prefs.torchIntensity else { return }
        prefs.torchIntensity = v
        if torchOn, let level = TorchPolicy.hardwareLevel(intensity: v, thermal: thermal) { camera.setTorch(level: level) }
        host?.toolPreferencesChanged()
    }

    public func accessibilityAdjustTorch(steps: Int) {
        guard torchOn else { return }
        setTorchIntensity(prefs.torchIntensity + Double(steps) * ToolController.accessibilityTorchStep)
    }

    // MARK: - Gestures (routed by LightController's single GestureEngine)

    /// - Parameters:
    ///   - tapPoint: release point of the last tap (for focus), from the engine.
    ///   - meterHold: user's meter hold setting.
    func handle(_ event: GestureEvent, tapPoint: Point?, meterHold: Double) {
        let now = clock.uptime
        switch event {
        case .touchBegan:
            // A new touch before a pending focus fires is either the second tap of a double tap
            // (decided at touch-down, reported at release) or a new gesture: never focus (I07).
            pendingFocus = nil
            indicatorsVisible = true
            indicatorHideAt = nil
        case let .adjust(dIntensity, dColor, _):
            if dIntensity != 0, torchOn { setTorchIntensity(prefs.torchIntensity + dIntensity) }
            if dColor != 0, isLive, sessionRunning {
                setZoom(ZoomMapping.zoom(from: zoom, delta: dColor, min: capabilities.minZoom, max: capabilities.maxZoom))
            }
        case let .flick(intensityDir, _):
            // Colour-axis flicks are ignored: jumping to maximum zoom would be disorienting.
            if intensityDir != 0, torchOn {
                setTorchIntensity(intensityDir > 0 ? ToolPreferences.torchIntensityRange.upperBound
                                                   : ToolPreferences.torchIntensityRange.lowerBound)
            }
        case let .tap(count):
            if count >= 2 {
                pendingFocus = nil          // the first tap of a double tap never focuses (I07)
                toggleTorch()
            } else if isLive, sessionRunning, capabilities.supportsFocusPoint, let p = tapPoint {
                pendingFocus = (p, now + doubleTapInterval)
            }
        case .longPress:
            pendingFocus = nil              // host opens the menu
        case .touchEnded, .cancelled:
            // Revealed controls must stay long enough to be reached (meters alone use meterHold).
            indicatorHideAt = now + max(meterHold, ToolController.controlsHold)
        }
        host?.toolDeadlinesChanged()
    }

    /// Pinch magnification (two fingers block the gesture engine, so torch is never changed).
    public func pinch(scale: Double, phase: PinchPhase) {
        guard isLive, sessionRunning else { pinchStartZoom = nil; return }
        switch phase {
        case .began:
            pinchStartZoom = zoom
            revealIndicators()
        case .changed:
            guard let start = pinchStartZoom, scale.isFinite, scale > 0 else { return }
            setZoom(start * scale)
        case .ended:
            pinchStartZoom = nil
            indicatorHideAt = clock.uptime + 1
            host?.toolDeadlinesChanged()
        }
    }

    public enum PinchPhase: Sendable { case began, changed, ended }

    public func revealIndicators() {
        indicatorsVisible = true
        indicatorHideAt = clock.uptime + 1.5
        host?.toolDeadlinesChanged()
    }

    // MARK: - Camera controls

    public func setZoom(_ factor: Double) {
        guard factor.isFinite else { return }
        let z = factor.clamped(capabilities.minZoom, capabilities.maxZoom)
        guard z != zoom else { return }
        zoom = z
        camera.setZoom(z)
    }

    public func setExposureBias(_ ev: Double) {
        guard ev.isFinite else { return }
        let v = ev.clamped(capabilities.minExposureBias, capabilities.maxExposureBias)
        guard v != exposureBias else { return }
        exposureBias = v
        camera.setExposureBias(v)
    }

    public func setFocusExposureLocked(_ locked: Bool) {
        guard capabilities.supportsFocusLock || capabilities.supportsExposureLock, locked != focusExposureLocked else { return }
        focusExposureLocked = locked
        camera.setFocusExposureLocked(locked)
    }

    public func setPreviewBrightness(_ value: Double) {
        let r = ToolPreferences.previewBrightnessRange
        let v = value.clamped(r.lowerBound, r.upperBound)
        guard v != prefs.previewBrightness else { return }
        prefs.previewBrightness = v
        host?.toolStateChanged()
        host?.toolPreferencesChanged()
    }

    public func setShowGrid(_ on: Bool) { updatePrefs { $0.showGrid = on } }
    public func setMirrorPreview(_ on: Bool) { updatePrefs { $0.mirrorPreview = on } }

    public func setVideoQuality(_ q: VideoQuality) {
        guard !recording.isActive, capabilities.videoQualities.contains(q), q != prefs.videoQuality else { return }
        updatePrefs { $0.videoQuality = q }
        if sessionRequested { camera.reconfigure(quality: effectiveVideoQuality, audio: audioActive) }
    }

    /// Enabling sound is the only path that asks for the microphone (ACCEPTANCE V04, V05).
    public func setRecordAudio(_ on: Bool) {
        guard !recording.isActive else { return }
        guard on else {
            updatePrefs { $0.recordAudio = false }
            if sessionRequested { camera.reconfigure(quality: effectiveVideoQuality, audio: false) }
            return
        }
        microphoneAuthorization = camera.microphoneAuthorization
        switch microphoneAuthorization {
        case .authorized:
            updatePrefs { $0.recordAudio = true }
            if sessionRequested { camera.reconfigure(quality: effectiveVideoQuality, audio: true) }
        case .notDetermined:
            camera.requestMicrophoneAccess { [weak self] granted in
                guard let self else { return }
                self.microphoneAuthorization = granted ? .authorized : .denied
                if granted {
                    self.setRecordAudio(true)
                } else {
                    self.show("Microphone access is off. Videos will be recorded without sound.")
                }
            }
        case .denied:
            show("Microphone access is off. Allow it in Settings to record sound.")
        }
    }

    private func updatePrefs(_ mutate: (inout ToolPreferences) -> Void) {
        var p = prefs
        mutate(&p)
        p = p.validated()
        guard p != prefs else { return }
        prefs = p
        host?.toolPreferencesChanged()
    }

    // MARK: - Freeze frame

    public func freeze() {
        guard isLive, sessionRunning, !recording.isActive else { return }
        let id = UUID()
        frozen = .capturing(id)
        pendingFocus = nil
        camera.captureStill(id: id, purpose: .freeze)
        host?.toolDeadlinesChanged()
    }

    /// Returns to live preview, discarding the frozen still unless the user saved it.
    public func unfreeze() {
        guard let f = frozen else { return }
        frozen = nil
        cancelRecognition()
        if !media.contains(where: { $0.id == f.id }) { mediaDriver.discard(id: f.id) }
        host?.toolDeadlinesChanged()
    }

    /// "Back to live": unfreezes and, if the session was paused (e.g. after backgrounding),
    /// resumes it — an explicit user action.
    public func returnToLive() {
        unfreeze()
        if !sessionRequested { resumeSession() }
    }

    public func saveFrozen() {
        guard case let .frozen(id) = frozen, !media.contains(where: { $0.id == id }) else { return }
        media.append(MediaItem(id: id, kind: .photo, state: .saving))
        save(id: id, kind: .photo)
    }

    // MARK: - Recognition (on demand, always on a frozen frame)

    public func recognize(_ kind: RecognitionKind) {
        guard mode == .inspection, !recognition.isBusy else { return }
        if case let .frozen(id) = frozen {
            run(kind, stillID: id)
        } else if frozen == nil, sessionRunning, !recording.isActive {
            recognition = .preparing(kind)
            pendingRecognition = kind
            freeze()
        }
    }

    private func run(_ kind: RecognitionKind, stillID id: UUID) {
        recognition = .running(kind)
        switch kind {
        case .text:
            recognizer.recognizeText(stillID: id) { [weak self] result in
                guard let self, self.recognition == .running(.text), self.frozen?.id == id else { return }
                switch result {
                case let .success(r):
                    self.recognition = r.isEmpty
                        ? .failed(.text, "No text found. Try more light, less glare, or moving closer.")
                        : .text(r)
                case let .failure(e):
                    self.recognition = .failed(.text, e.message)
                }
            }
        case .codes:
            recognizer.detectCodes(stillID: id) { [weak self] result in
                guard let self, self.recognition == .running(.codes), self.frozen?.id == id else { return }
                switch result {
                case let .success(codes):
                    self.recognition = codes.isEmpty
                        ? .failed(.codes, "No QR code or barcode found. Fill the frame with the code and hold steady.")
                        : .codes(codes)
                case let .failure(e):
                    self.recognition = .failed(.codes, e.message)
                }
            }
        }
    }

    /// Closes the result (the frozen frame stays for another try).
    public func dismissRecognition() { cancelRecognition() }

    private func cancelRecognition() {
        if recognition.isBusy { recognizer.cancelAll() }
        recognition = .idle
        pendingRecognition = nil
    }

    // MARK: - Photo and video capture

    public func capturePhoto() {
        guard isLive, sessionRunning else { return }
        let id = UUID()
        media.append(MediaItem(id: id, kind: .photo, state: .capturing))
        captureCount += 1
        camera.captureStill(id: id, purpose: .save)
    }

    public func toggleRecording() {
        if recording.isActive { stopRecording() } else { startRecording() }
    }

    public func startRecording() {
        guard isLive, sessionRunning, recording == .idle else { return }
        let id = UUID()
        recording = .starting(id)
        camera.startRecording(id: id, audio: audioActive)
    }

    public func stopRecording() {
        switch recording {
        case let .starting(id), let .recording(id, _):
            recording = .finishing(id)
            camera.stopRecording()
        case .idle, .finishing:
            break
        }
    }

    public func retrySave(id: UUID) {
        guard let i = media.firstIndex(where: { $0.id == id }), case .failed = media[i].state else { return }
        media[i].state = .saving
        save(id: id, kind: media[i].kind)
    }

    /// Explicit user choice only.
    public func discardMedia(id: UUID) {
        guard media.contains(where: { $0.id == id }) else { return }
        media.removeAll { $0.id == id }
        if frozen?.id != id { mediaDriver.discard(id: id) }
    }

    private func save(id: UUID, kind: MediaKind) {
        mediaDriver.save(id: id, kind: kind) { [weak self] result in
            guard let self, let i = self.media.firstIndex(where: { $0.id == id }) else { return }
            switch result {
            case .saved:
                self.media.remove(at: i)
                self.show(kind == .photo ? "Photo saved to Photos." : "Video saved to Photos.")
            case .denied:
                self.media[i].state = .failed("Photos access is off. Allow adding to Photos in Settings, or share it.")
            case let .failed(message):
                self.media[i].state = .failed(message)
            }
        }
    }

    // MARK: - Driver events

    public func handle(_ event: CameraEvent) {
        switch event {
        case let .torchChanged(level, available):
            effectiveTorchLevel = level
            torchAvailable = available
            if torchOn, level == nil, !available {
                torchOn = false
                show("The torch is unavailable right now (the device may be too hot or the camera busy).")
                host?.toolStateChanged()
            }
        case let .torchFailed(message):
            if torchOn { torchOn = false; host?.toolStateChanged() }
            show(message)
        case let .sessionRunning(running):
            sessionRunning = running
            if running {
                interruption = nil
                // The driver starts each session at defaults; re-send the user's choices.
                camera.setZoom(zoom)
                if exposureBias != 0 { camera.setExposureBias(exposureBias) }
                if focusExposureLocked { focusExposureLocked = false }
            }
        case let .sessionInterrupted(reason):
            interruption = reason
            // An interruption never leads to the torch relighting or the camera restarting by
            // itself (S03): AVFoundation would resume the session when it ends, so stop it and let
            // the view offer Resume. (Background is released by sceneDidEnterBackground.)
            if torchOn { setTorchOn(false) }
            if reason != .background, sessionRequested {
                camera.stopSession()
                sessionRequested = false
                sessionRunning = false
                host?.toolStateChanged()
            }
            if reason == .systemPressure { show("The camera paused because the device is under heavy load or hot.") }
        case .sessionInterruptionEnded:
            interruption = nil
        case let .sessionFailed(message):
            sessionError = message
            sessionRunning = false
            sessionRequested = false
            if case .starting = recording { recording = .idle }
        case let .stillCaptured(id, purpose):
            stillCaptured(id: id, purpose: purpose)
        case let .stillFailed(id, message):
            if frozen?.id == id {
                frozen = nil
                if case let .preparing(kind) = recognition { recognition = .failed(kind, message) }
                pendingRecognition = nil
                show("Couldn't capture the frame: \(message)")
            }
            if let i = media.firstIndex(where: { $0.id == id }) {
                media.remove(at: i)                 // nothing was captured, nothing to keep
                show("Couldn't take the photo: \(message)")
            }
        case let .recordingStarted(id):
            if recording == .starting(id) { recording = .recording(id, startedAt: clock.uptime) }
        case let .recordingFinished(id, outcome):
            if recording.isActive { recording = .idle }
            switch outcome {
            case .complete:
                media.append(MediaItem(id: id, kind: .video, state: .saving))
                save(id: id, kind: .video)
            case let .interrupted(reason):
                media.append(MediaItem(id: id, kind: .video, state: .saving))
                save(id: id, kind: .video)
                show("Recording stopped: \(reason). The recorded part is being saved.")
            case let .failed(message):
                show("Recording failed: \(message)")
            }
        case let .thermalChanged(level):
            thermalChanged(level)
        }
        host?.toolDeadlinesChanged()
    }

    private func stillCaptured(id: UUID, purpose: StillPurpose) {
        switch purpose {
        case .freeze:
            guard frozen == .capturing(id) else {
                if !media.contains(where: { $0.id == id }) { mediaDriver.discard(id: id) }   // stale
                return
            }
            frozen = .frozen(id)
            if let kind = pendingRecognition {
                pendingRecognition = nil
                run(kind, stillID: id)
            }
        case .save:
            guard let i = media.firstIndex(where: { $0.id == id }) else { return }
            media[i].state = .saving
            save(id: id, kind: .photo)
        }
    }

    private func thermalChanged(_ level: ThermalLevel) {
        let old = thermal
        thermal = level
        guard torchOn else { return }
        if let cap = TorchPolicy.maxLevel(thermal: level) {
            camera.setTorch(level: min(prefs.torchIntensity, cap))
            if level >= .serious, old < .serious, !warnedThermal {
                warnedThermal = true
                show("The device is warm, so the torch is limited to half power.")
            }
        } else {
            torchOn = false
            camera.setTorch(level: nil)
            show("The torch turned off because the device is too hot.")
            host?.toolStateChanged()
        }
    }

    // MARK: - Lifecycle (forwarded by LightController)

    func sceneWillResignActive() {
        pendingFocus = nil
        pinchStartZoom = nil
    }

    /// Background: release everything. Nothing is re-acquired automatically on return (S03).
    func sceneDidEnterBackground() {
        backgrounded = true
        if mode != .screenLight || torchOn || sessionRequested {
            let keepFrozen = frozen
            if recording.isActive { stopRecording() }
            if recognition.isBusy { cancelRecognition() }   // finished results stay readable
            pendingFocus = nil
            if sessionRequested { camera.stopSession(); sessionRequested = false }
            sessionRunning = false
            setTorchOn(false)
            frozen = keepFrozen            // the frozen still stays for inspection on return
        }
        indicatorsVisible = false
        indicatorHideAt = nil
    }

    func sceneWillEnterForeground() {
        backgrounded = false
        cameraAuthorization = camera.cameraAuthorization
        microphoneAuthorization = camera.microphoneAuthorization
    }

    func appWillTerminate() {
        if let f = frozen, !media.contains(where: { $0.id == f.id }) { mediaDriver.discard(id: f.id) }
        if recording.isActive { camera.stopRecording() }
        if torchOn || effectiveTorchLevel != nil { camera.setTorch(level: nil); torchOn = false }
        if sessionRequested { camera.stopSession(); sessionRequested = false }
    }

    // MARK: - Notices and deadlines

    public func show(_ text: String) {
        notice = ToolNotice(text)
        noticeHideAt = clock.uptime + ToolController.noticeDuration
        host?.toolDeadlinesChanged()
    }

    var nextDeadline: Double? {
        [indicatorHideAt, noticeHideAt, pendingFocus?.at, focusIndicatorHideAt].compactMap { $0 }.min()
    }

    func tick() {
        let now = clock.uptime
        if let t = indicatorHideAt, now >= t - 1e-9 { indicatorsVisible = false; indicatorHideAt = nil }
        if let t = noticeHideAt, now >= t - 1e-9 { notice = nil; noticeHideAt = nil }
        if let t = focusIndicatorHideAt, now >= t - 1e-9 { focusIndicator = nil; focusIndicatorHideAt = nil }
        if let f = pendingFocus, now >= f.at - 1e-9 {
            pendingFocus = nil
            if isLive, sessionRunning {
                if focusExposureLocked { focusExposureLocked = false }   // tapping re-focuses (unlocks)
                camera.focus(atViewPoint: f.point)
                focusIndicator = f.point
                focusIndicatorHideAt = now + ToolController.focusIndicatorDuration
            }
        }
    }
}
