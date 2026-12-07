import Foundation
import Combine

/// The single authoritative app state and coordinator (DECISIONS D-03, D-16).
///
/// It owns the screen light and the app mode coordination: the secondary tools (rear torch,
/// camera inspection) are a child `ToolController` that this object creates, routes gestures
/// and lifecycle to, and derives display output and keep-awake from. There is still exactly one
/// gesture engine, one brightness session and one wake scheduler.
///
/// Gestures, favorites, timer, settings, lifecycle and accessibility all mutate state only
/// through this main-actor object. It derives the effective display output and pushes it to the
/// one BrightnessSession; views only read it. All time comes from the injected clock and all
/// deferred work runs through `tick()` at `nextDeadline`, so behaviour is deterministic in tests.
@MainActor
public final class LightController: ObservableObject {
    // MARK: Observable state (read by views)

    /// The user's selected light. Persisted. Never modified by fade or off.
    @Published public private(set) var level: LightLevel
    @Published public private(set) var isOn = true
    @Published public private(set) var isLocked = false
    @Published public private(set) var settings: Settings
    @Published public private(set) var favorites: [Favorite]
    @Published public private(set) var timer: SleepTimer?
    @Published public private(set) var metersVisible = false
    @Published public private(set) var isInteracting = false
    /// Transient dark-safe hint shown when touching while locked or after lock changes.
    @Published public private(set) var lockHintVisible = false
    @Published public private(set) var isMenuOpen = false
    /// False while backgrounded or before the display has been acquired: render black so the
    /// launch frame and the app-switcher snapshot can never flash (DECISIONS D-08).
    @Published public private(set) var displayActive = false
    /// Current timer fade multiplier (1 = no fade). Effective only; never persisted.
    @Published public private(set) var fadeFactor: Double = 1
    @Published public private(set) var lastLoadOutcome: LoadOutcome
    /// Direction of the most recent colour movement (+1 cooler, -1 warmer) for the meter's
    /// "next threshold" indicator.
    @Published public private(set) var lastColorDirection = 1

    // MARK: Dependencies

    private let store: StateStore
    private let driver: DisplayDriver
    private let haptics: HapticsDriver?
    private let clock: MonotonicClock
    private let scheduler: WakeScheduler?
    public let calibration: BrightnessCalibration
    private let session: BrightnessSession

    // MARK: Private bookkeeping

    private var engine: GestureEngine
    private var meterHideAt: Double?
    private var lockHintHideAt: Double?
    private var saveAt: Double?
    /// After cancelling a timer mid-fade, output ramps back up instead of jumping (no flash).
    private var recovery: (start: Double, from: Double)?
    private var idleTimerDisabled: Bool?
    private var lastHapticTime: Double = -.infinity
    private(set) var scenePhase: ScenePhase = .background
    public private(set) var lastSaveError: String?

    /// Secondary tools (torch, inspection). Sole owner of their state; see ToolController.
    public let tools: ToolController

    public enum ScenePhase: Equatable, Sendable { case active, inactive, background }

    public static let saveDebounce = 0.5
    public static let lockHintDuration = 1.2
    public static let fadeTickInterval = 0.1
    public static let hapticMinInterval = 0.06
    public static let accessibilityIntensityStep = 0.05
    public static let fadeRecoveryDuration = 2.0

    public init(store: StateStore,
                driver: DisplayDriver,
                haptics: HapticsDriver? = nil,
                clock: MonotonicClock = SystemClock(),
                scheduler: WakeScheduler? = nil,
                tuning: GestureTuning = .standard,
                calibration: BrightnessCalibration = .standard,
                camera: CameraDriver? = nil,
                media: MediaDriver? = nil,
                recognizer: RecognitionDriver? = nil) {
        self.store = store
        self.driver = driver
        self.haptics = haptics
        self.clock = clock
        self.scheduler = scheduler
        self.calibration = calibration
        self.session = BrightnessSession(driver: driver, clock: clock)
        let (persisted, outcome) = store.load()
        let settings = persisted.settings.validated()
        self.settings = settings
        self.favorites = persisted.favorites
        self.level = (settings.restoreOnLaunch ? persisted.lastLevel : .firstLaunch).clamped(to: settings)
        self.lastLoadOutcome = outcome
        var engine = GestureEngine(tuning: tuning)
        engine.sensitivity = settings.sensitivity
        engine.momentum = settings.momentum
        self.engine = engine
        self.tools = ToolController(camera: camera ?? UnavailableCameraDriver(),
                                    media: media ?? NullMediaDriver(),
                                    recognizer: recognizer ?? NullRecognitionDriver(),
                                    clock: clock, prefs: persisted.tools,
                                    doubleTapInterval: tuning.doubleTapInterval)
        self.tools.host = self
    }

    /// Current app mode (owned by `tools`). Always `.screenLight` at launch.
    public var mode: AppMode { tools.mode }

    // MARK: - Derived output

    public var effectiveIntensity: Double { level.intensity * fadeFactor }

    /// The colour the light is set to (before attenuation), respecting discrete mode.
    public var selectedColor: RGB { Spectrum.emittedColor(at: level.colorPosition, discrete: settings.discreteColor) }

    public var output: DisplayOutput {
        switch tools.mode {
        case .screenLight:
            return screenLightOutput
        case .torch:
            // Nearly black screen; backlight no brighter than the screen light was (and never
            // above the ceiling), so switching to the torch never brightens the display.
            return DisplayOutput(hardwareBrightness: min(screenLightOutput.hardwareBrightness, LightController.torchScreenCeiling),
                                 pixelScale: 0, color: .black, isOff: false)
        case .inspection:
            return DisplayOutput(hardwareBrightness: tools.prefs.previewBrightness, pixelScale: 0, color: .black, isOff: false)
        }
    }

    /// What the screen light would emit, regardless of mode.
    public var screenLightOutput: DisplayOutput {
        guard isOn else { return .off }
        return BrightnessMapping.output(intensity: effectiveIntensity, color: selectedColor, calibration: calibration)
    }

    /// Display backlight ceiling while the rear torch is in use.
    public static let torchScreenCeiling = 0.3

    /// What the full-screen surface paints right now.
    public var renderColor: RGB { displayActive ? output.color : .black }

    /// Palette for every app-controlled surface. When off, uses the dimmest light of the selected
    /// hue so menus stay visible without exceeding the app's minimum light.
    public var palette: SafePalette {
        if tools.mode != .screenLight {
            // Tool screens are black or show the camera image: controls use the selected hue at
            // a readable level (still never cooler than the selected light).
            return SafePalette(reference: selectedColor.scaledLight(0.85), readableMenus: false, hue: selectedColor)
        }
        let reference: RGB
        if isOn && displayActive {
            reference = output.color
        } else {
            reference = BrightnessMapping.output(intensity: 0, color: selectedColor, calibration: calibration).color
        }
        return SafePalette(reference: reference, readableMenus: settings.readableMenus, hue: selectedColor)
    }

    public var gestureEngineIsTracking: Bool { engine.isTracking }

    // MARK: - Touch

    public func handleTouch(_ input: TouchInput) {
        guard !isMenuOpen, displayActive else {
            if engine.isTracking { process(engine.cancel()) }
            return
        }
        process(engine.handle(input))
    }

    /// Cancels an in-flight gesture (rotation, size change, interruption).
    public func cancelGesture() {
        process(engine.cancel())
    }

    private func process(_ events: [GestureEvent]) {
        for event in events { apply(event) }
        refreshWake()
    }

    private func apply(_ event: GestureEvent) {
        if tools.mode != .screenLight {
            // Same engine, tool semantics (D-16): vertical = torch, horizontal = zoom (inspection
            // only), double tap = torch, single tap = indicators/focus, long press = menu.
            if event == .longPress { openMenu() }
            tools.handle(event, tapPoint: engine.lastTapPoint, meterHold: settings.meterHoldSeconds)
            return
        }
        let now = clock.uptime
        switch event {
        case .touchBegan:
            isInteracting = true
            if isLocked {
                showLockHint(now: now)
            } else if isOn {
                metersVisible = true
                meterHideAt = nil
            }
        case let .adjust(dIntensity, dColor, _):
            guard isOn, !isLocked else { return }
            adjust(dIntensity: dIntensity, dColor: dColor)
        case let .flick(intensityDir, colorDir):
            guard isOn, !isLocked else { return }
            var target = level
            if intensityDir != 0 { target.intensity = intensityDir > 0 ? settings.maxIntensity : settings.minIntensity }
            if colorDir != 0 {
                target.colorPosition = colorDir > 0 ? settings.coolestColor : settings.warmestColor
                lastColorDirection = colorDir
            }
            if target != level { play(.limit) }
            setLevel(target, userInitiated: true)
        case let .tap(count):
            if count >= 2 {
                guard !isLocked else { showLockHint(now: now); return }
                setOn(!isOn)
            }
            // Single tap: meters were already revealed on touch-down (when on and unlocked).
        case .longPress:
            if isLocked {
                isLocked = false
                engine.longPressDuration = engine.tuning.longPressDuration
                play(.lock)
                showLockHint(now: now)
            } else {
                openMenu()
            }
        case .touchEnded, .cancelled:
            isInteracting = false
            if metersVisible { meterHideAt = now + settings.meterHoldSeconds }
            scheduleSave()
        }
    }

    private func adjust(dIntensity: Double, dColor: Double) {
        let before = level
        var target = level
        if dIntensity != 0 {
            target.intensity = (level.intensity + dIntensity).clamped(settings.minIntensity, settings.maxIntensity)
        }
        if dColor != 0 {
            target.colorPosition = (level.colorPosition + dColor).clamped(settings.warmestColor, settings.coolestColor)
            lastColorDirection = dColor > 0 ? 1 : -1
        }
        guard target != before else { return }
        // Haptics: entering a limit, or crossing a landmark/threshold.
        let hitIntensityLimit = target.intensity != before.intensity &&
            (target.intensity == settings.minIntensity || target.intensity == settings.maxIntensity)
        let hitColorLimit = target.colorPosition != before.colorPosition &&
            (target.colorPosition == settings.warmestColor || target.colorPosition == settings.coolestColor)
        if hitIntensityLimit || hitColorLimit {
            play(.limit)
        } else if settings.detentHaptics, crossedDetent(from: before.colorPosition, to: target.colorPosition) {
            play(.landmark)
        }
        setLevel(target, userInitiated: true)
    }

    private func crossedDetent(from a: Double, to b: Double) -> Bool {
        guard a != b else { return false }
        let marks = settings.discreteColor ? Spectrum.thresholds : Spectrum.landmarks.map(\.position)
        let lo = min(a, b), hi = max(a, b)
        return marks.contains { $0 > lo && $0 <= hi && $0 != a }
    }

    // MARK: - Light state

    private func setLevel(_ newLevel: LightLevel, userInitiated: Bool) {
        level = newLevel.clamped(to: settings)
        pushOutput(userInitiated: userInitiated)
    }

    public func setOn(_ on: Bool) {
        guard on != isOn else { return }
        isOn = on
        if on {
            // Brief confirmation; meters are darker than the light, so this cannot flash.
            metersVisible = true
            meterHideAt = isInteracting ? nil : clock.uptime + settings.meterHoldSeconds
        } else {
            metersVisible = false
            meterHideAt = nil
        }
        play(.toggle)
        pushOutput(userInitiated: true)
        refreshWake()
    }

    public func toggleOn() { setOn(!isOn) }

    public func setLocked(_ locked: Bool) {
        guard locked != isLocked else { return }
        isLocked = locked
        engine.longPressDuration = locked ? engine.tuning.unlockLongPressDuration : engine.tuning.longPressDuration
        process(engine.cancel())
        metersVisible = false
        meterHideAt = nil
        play(.lock)
        showLockHint(now: clock.uptime)
        refreshWake()
    }

    public func toggleLock() { setLocked(!isLocked) }

    /// Applies a light from a favorite, shortcut or intent: clamps to current limits, turns on.
    public func apply(level newLevel: LightLevel) {
        if tools.mode != .screenLight { tools.returnToScreenLight() }
        if !isOn { isOn = true }
        setLevel(newLevel, userInitiated: true)
        scheduleSave()
        refreshWake()
    }

    // MARK: - Menu

    public func openMenu() {
        process(engine.cancel())
        isMenuOpen = true
        metersVisible = false
        meterHideAt = nil
        isInteracting = false
        play(.selection)
        refreshWake()
    }

    public func closeMenu() {
        isMenuOpen = false
        refreshWake()
    }

    // MARK: - Mode transitions (deliberate user actions; D-16)

    public func enterTorch() { enterTool { $0.enterTorch() } }
    public func enterInspection() { enterTool { $0.enterInspection() } }

    private func enterTool(_ enter: (ToolController) -> Void) {
        process(engine.cancel())
        isMenuOpen = false
        metersVisible = false
        meterHideAt = nil
        lockHintVisible = false
        if isLocked {                       // lock belongs to the screen light
            isLocked = false
            engine.longPressDuration = engine.tuning.longPressDuration
        }
        enter(tools)
        refreshWake()
    }

    /// Back to the primary light; turns the torch off and releases the camera (A06).
    public func returnToScreenLight() {
        process(engine.cancel())
        isMenuOpen = false
        tools.returnToScreenLight()
        refreshWake()
    }

    // MARK: - Accessibility equivalents (VoiceOver adjustable + custom actions)

    public func accessibilityAdjustIntensity(steps: Int) {
        guard isOn, !isLocked else { return }
        let delta = Double(steps) * LightController.accessibilityIntensityStep
        setLevel(LightLevel(intensity: (level.intensity + delta).clamped(settings.minIntensity, settings.maxIntensity),
                            colorPosition: level.colorPosition), userInitiated: true)
        scheduleSave()
        refreshWake()
    }

    /// Steps to the next landmark warmer (-1) or cooler (+1), within the colour endpoints.
    public func accessibilityStepColor(direction: Int) {
        guard isOn, !isLocked else { return }
        let next = Spectrum.nextLandmarkPosition(from: level.colorPosition, direction: direction)
            ?? (direction > 0 ? 1 : 0)
        lastColorDirection = direction > 0 ? 1 : -1
        setLevel(LightLevel(intensity: level.intensity,
                            colorPosition: next.clamped(settings.warmestColor, settings.coolestColor)),
                 userInitiated: true)
        scheduleSave()
        refreshWake()
    }

    public var accessibilityValueDescription: String {
        let state = isOn ? "\(level.intensityPercent) percent intensity" : "Off"
        let lock = isLocked ? ", locked" : ""
        let timerText = timer.map { ", sleep timer \(Self.formatRemaining($0.remaining(at: clock.continuous))) remaining" } ?? ""
        return "\(Spectrum.describe(position: level.colorPosition)), \(state)\(lock)\(timerText)"
    }

    // MARK: - Favorites

    @discardableResult
    public func addFavoriteFromCurrent(name: String? = nil) -> Favorite {
        let fav = Favorite(name: name ?? Favorite.autoName(for: level), level: level)
        favorites.append(fav)
        persistNow()
        return fav
    }

    public func applyFavorite(id: UUID) {
        guard let fav = favorites.first(where: { $0.id == id }) else { return }
        apply(level: fav.level)
    }

    public func renameFavorite(id: UUID, to name: String) {
        guard let i = favorites.firstIndex(where: { $0.id == id }) else { return }
        favorites[i].name = Favorite.sanitizedName(name, fallback: favorites[i].name)
        persistNow()
    }

    public func updateFavoriteToCurrent(id: UUID) {
        guard let i = favorites.firstIndex(where: { $0.id == id }) else { return }
        favorites[i].level = level
        persistNow()
    }

    public func moveFavorite(from: Int, to: Int) {
        favorites.moveFavorite(from: from, to: to)
        persistNow()
    }

    public func deleteFavorite(id: UUID) {
        favorites.removeAll { $0.id == id }
        persistNow()
    }

    // MARK: - Sleep timer

    public func startTimer() {
        let duration = settings.timerMinutes * 60
        let fade = settings.timerFade ? min(settings.timerFadeMinutes * 60, duration) : 0
        timer = SleepTimer(startedAt: clock.continuous, duration: duration, fadeDuration: fade)
        recovery = nil
        fadeFactor = 1
        refreshWake()
    }

    public func cancelTimer() {
        timer = nil
        if fadeFactor < 1 {
            recovery = (clock.uptime, fadeFactor)
        } else {
            fadeFactor = 1
        }
        pushOutput(userInitiated: false)
        refreshWake()
    }

    public var timerRemaining: Double? { timer?.remaining(at: clock.continuous) }

    /// Evaluates fade and expiry. Expiry turns the light off (releasing keep-awake) without
    /// touching the saved intensity.
    private func evaluateTimer() {
        guard let timer else {
            if let r = recovery {
                let t = ((clock.uptime - r.start) / LightController.fadeRecoveryDuration).unitClamped
                let factor = r.from + (1 - r.from) * t
                if t >= 1 { recovery = nil }
                if factor != fadeFactor { fadeFactor = factor; pushOutput(userInitiated: false) }
            } else if fadeFactor != 1 {
                fadeFactor = 1
                pushOutput(userInitiated: false)
            }
            return
        }
        let now = clock.continuous
        if timer.isExpired(at: now) {
            self.timer = nil
            fadeFactor = 1
            if isOn {
                isOn = false
                metersVisible = false
                meterHideAt = nil
            }
            // The sleep timer turns off whatever light is on, including the rear torch (D-16).
            if tools.torchOn { tools.setTorchOn(false) }
            pushOutput(userInitiated: false)
            return
        }
        let factor = timer.fadeFactor(at: now)
        if factor != fadeFactor {
            fadeFactor = factor
            pushOutput(userInitiated: false)
        }
    }

    public static func formatRemaining(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.up))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: - Settings

    public func updateSettings(_ mutate: (inout Settings) -> Void) {
        var s = settings
        mutate(&s)
        s = s.validated()
        guard s != settings else { return }
        settings = s
        engine.sensitivity = s.sensitivity
        engine.momentum = s.momentum
        level = level.clamped(to: s)
        pushOutput(userInitiated: true)
        scheduleSave()
        refreshWake()
    }

    public func resetSettings() {
        updateSettings { $0 = Settings() }
    }

    // MARK: - Lifecycle (DECISIONS D-08)

    /// Scene is about to be visible (launch or return from background). Evaluate the timer
    /// first so an expired timer never relights, then acquire brightness, then render.
    public func sceneWillEnterForeground() {
        scenePhase = .inactive
        tools.sceneWillEnterForeground()
        evaluateTimer()
        session.acquire(target: output.hardwareBrightness)
        displayActive = true
        updateIdleTimer()
        refreshWake()
    }

    public func sceneDidBecomeActive() {
        if !displayActive { sceneWillEnterForeground() }
        let wasInactiveWithSession = scenePhase == .inactive && session.isAcquired
        scenePhase = .active
        evaluateTimer()
        if wasInactiveWithSession {
            session.reconcileAfterInactive(target: output.hardwareBrightness)
        } else {
            session.acquire(target: output.hardwareBrightness)
        }
        updateIdleTimer()
        refreshWake()
    }

    /// Interruption (Control Center, call banner, app switcher). Our light stays visible, so the
    /// baseline is restored only if doing so would not brighten the screen.
    public func sceneWillResignActive() {
        scenePhase = .inactive
        process(engine.cancel())
        tools.sceneWillResignActive()
        session.cancelPendingReassert()
        session.relinquish(allowBrightening: false)
        flushSave()
    }

    public func sceneDidEnterBackground() {
        scenePhase = .background
        process(engine.cancel())
        displayActive = false           // black before the system snapshot is taken
        metersVisible = false
        meterHideAt = nil
        isInteracting = false
        tools.sceneDidEnterBackground()     // torch off, recording finalised, camera released
        session.relinquish(allowBrightening: true)
        updateIdleTimer()
        flushSave()
        scheduler?.scheduleWake(atUptime: nil)
    }

    public func appWillTerminate() {
        tools.appWillTerminate()
        session.relinquish(allowBrightening: true)
        driver.setIdleTimerDisabled(false)
        idleTimerDisabled = false
        flushSave()
    }

    /// Called for UIScreen.brightnessDidChangeNotification.
    public func systemBrightnessChanged() {
        session.externalChangeObserved(whileActive: scenePhase == .active)
        refreshWake()
    }

    public var brightnessSessionIsAcquired: Bool { session.isAcquired }

    // MARK: - Output plumbing

    private func pushOutput(userInitiated: Bool) {
        if displayActive && session.isAcquired {
            session.update(target: output.hardwareBrightness, userInitiated: userInitiated)
        }
        updateIdleTimer()
    }

    private func updateIdleTimer() {
        let lit: Bool
        switch tools.mode {
        case .screenLight: lit = isOn
        case .torch: lit = tools.torchOn
        // Paused camera (after background, denied, failed) may sleep; a frozen frame may not.
        case .inspection: lit = tools.sessionRequested || tools.torchOn || tools.frozen != nil
        }
        let desired = settings.keepAwake && lit && displayActive && scenePhase != .background
        guard desired != idleTimerDisabled else { return }
        idleTimerDisabled = desired
        driver.setIdleTimerDisabled(desired)
    }

    private func play(_ kind: HapticKind) {
        guard settings.haptics, let haptics else { return }
        let now = clock.uptime
        guard now - lastHapticTime >= LightController.hapticMinInterval else { return }
        lastHapticTime = now
        haptics.play(kind)
    }

    /// Suppressed while off: nothing may light up in the off state (G07).
    private func showLockHint(now: Double) {
        guard isOn else { return }
        lockHintVisible = true
        lockHintHideAt = now + LightController.lockHintDuration
    }

    // MARK: - Deadlines

    /// Host calls this when the scheduled wake fires (and may call it any time; it is idempotent).
    public func tick() {
        let now = clock.uptime
        process(engine.tick(time: now))
        if let t = meterHideAt, now >= t, !isInteracting {
            metersVisible = false
            meterHideAt = nil
        }
        if let t = lockHintHideAt, now >= t {
            lockHintVisible = false
            lockHintHideAt = nil
        }
        if let t = saveAt, now >= t { flushSave() }
        session.tick()
        tools.tick()
        evaluateTimer()
        refreshWake()
    }

    /// Earliest uptime at which `tick()` has work to do.
    public var nextDeadline: Double? {
        var candidates = [engine.nextDeadline, meterHideAt, lockHintHideAt, saveAt, session.reassertDue, tools.nextDeadline].compactMap { $0 }
        if recovery != nil { candidates.append(clock.uptime + LightController.fadeTickInterval) }
        if let timer, scenePhase != .background {
            let nowC = clock.continuous, nowU = clock.uptime
            if timer.isFading(at: nowC) || timer.fadeDuration == 0 && timer.remaining(at: nowC) < LightController.fadeTickInterval {
                candidates.append(nowU + LightController.fadeTickInterval)
            } else {
                let untilFade = timer.remaining(at: nowC) - timer.fadeDuration
                candidates.append(nowU + max(untilFade, LightController.fadeTickInterval))
            }
        }
        return candidates.min()
    }

    private func refreshWake() {
        guard scenePhase != .background else { return }
        scheduler?.scheduleWake(atUptime: nextDeadline)
    }

    // MARK: - Persistence

    public var persistedState: PersistedState {
        var s = PersistedState()
        s.lastLevel = level
        s.settings = settings
        s.favorites = favorites
        s.hasSeededFavorites = true
        s.tools = tools.prefs
        return s
    }

    private func scheduleSave() {
        saveAt = clock.uptime + LightController.saveDebounce
    }

    private func persistNow() {
        saveAt = nil
        do { try store.save(persistedState); lastSaveError = nil } catch { lastSaveError = "\(error)" }
    }

    public func flushSave() {
        guard saveAt != nil else { return }
        persistNow()
    }
}

extension LightController: ToolHost {
    public func toolStateChanged() {
        pushOutput(userInitiated: true)
        refreshWake()
    }

    public func toolPreferencesChanged() {
        scheduleSave()
        refreshWake()
    }

    /// Also re-derives keep-awake, which depends on session/freeze state (cheap, idempotent).
    public func toolDeadlinesChanged() {
        updateIdleTimer()
        refreshWake()
    }
}
