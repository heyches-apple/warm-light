import Foundation
import Testing
@testable import ScreenLightCore

extension Harness {
    /// Inspection with camera permission already granted and the session reported running.
    func runningInspection(torch: Bool = true) {
        camera.cameraAuthorization = .authorized
        controller.enterInspection()
        tools.handle(.sessionRunning(true))
        if !torch, tools.torchOn { tools.setTorchOn(false) }
    }

    var now: Double { clock.uptime + 0.1 }
}

/// Product integrity and mode coordination (A01–A08, S01–S03).
@MainActor
@Suite("Tools: launch, modes, hardware release")
struct ToolModeTests {
    // A01, A07, A03, T08
    @Test func launchIsScreenLightWithNoHardwareOrPermissionActivity() {
        var state = PersistedState()
        state.tools.torchIntensity = 0.9
        let h = Harness(state: state, camera: FakeCameraDriver(camera: .authorized, microphone: .authorized))
        #expect(h.controller.mode == .screenLight)
        #expect(!h.tools.torchOn)
        #expect(h.camera.torchRequests.isEmpty && h.camera.sessionStarts.isEmpty)
        #expect(h.camera.cameraRequests == 0 && h.camera.microphoneRequests == 0)
        #expect(h.tools.prefs.torchIntensity == 0.9)          // preference kept, not activated (T06)
    }

    // A02 still holds with the tools present.
    @Test func firstLaunchDefaultsAreUnchanged() {
        let h = Harness()
        #expect(h.controller.level == .firstLaunch && h.controller.isOn)
        #expect(h.controller.renderColor != .black)
    }

    // A05, T01
    @Test func torchFromMenuLightsWithoutCameraSessionOrPermission() {
        let h = Harness()
        h.controller.openMenu()
        h.controller.enterTorch()
        #expect(h.controller.mode == .torch && !h.controller.isMenuOpen)
        #expect(h.tools.torchOn)
        #expect(h.camera.torchRequests == [0.5])
        #expect(h.camera.sessionStarts.isEmpty && h.camera.cameraRequests == 0)
        #expect(h.controller.renderColor == .black)            // nearly black screen
    }

    @Test func torchScreenNeverBrighterThanTheLightWas() {
        var state = PersistedState()
        state.lastLevel = LightLevel(intensity: 1, colorPosition: 1)
        let h = Harness(state: state)
        #expect(h.controller.output.hardwareBrightness > LightController.torchScreenCeiling)
        h.controller.enterTorch()
        #expect(h.controller.output.hardwareBrightness == LightController.torchScreenCeiling)
        let dim = Harness()                                    // first launch: hardware 0
        dim.controller.enterTorch()
        #expect(dim.controller.output.hardwareBrightness == 0)
    }

    // A06, I11
    @Test func returningToScreenLightReleasesEverything() {
        let h = Harness()
        h.runningInspection()
        h.tools.startRecording()
        let rec = h.camera.recordingStarts.last!.0
        h.tools.handle(.recordingStarted(rec))
        h.controller.returnToScreenLight()
        #expect(h.controller.mode == .screenLight)
        #expect(h.camera.recordingStops == 1)
        #expect(h.camera.sessionStops == 1)
        #expect(h.camera.lastTorch == .some(nil))
        #expect(!h.tools.torchOn && !h.tools.sessionRequested)
        #expect(h.controller.renderColor != .black)            // light is back
        h.tools.handle(.recordingFinished(rec, .complete))       // finalisation still saves
        #expect(h.media.saves.map(\.0) == [rec])
    }

    // A04
    @Test func screenLightGesturesAreUntouchedByTools() {
        let h = Harness()
        let before = h.controller.level
        h.play(Trace.drag(dx: 0, dy: -200, duration: 0.8, start: h.now))
        #expect(h.controller.level.intensity > before.intensity)
        #expect(h.camera.torchRequests.isEmpty)
    }

    // A08: favorites and intents return to the light.
    @Test func applyingAFavoriteLeavesTheTool() {
        let h = Harness()
        h.controller.enterTorch()
        let fav = h.controller.favorites[0]
        h.controller.applyFavorite(id: fav.id)
        #expect(h.controller.mode == .screenLight && !h.tools.torchOn)
        #expect(h.controller.level == fav.level.clamped(to: h.controller.settings))
    }

    @Test func enteringAToolUnlocksAndClosesMenu() {
        let h = Harness()
        h.controller.setLocked(true)
        h.controller.enterTorch()
        #expect(!h.controller.isLocked)
        h.controller.returnToScreenLight()
        #expect(!h.controller.isLocked)
    }

    // S01
    @Test func cameraDenialDoesNotAffectScreenLight() {
        let h = Harness(camera: FakeCameraDriver(camera: .notDetermined))
        h.camera.grantCamera = false
        h.controller.enterInspection()
        #expect(h.camera.cameraRequests == 1)
        #expect(h.tools.cameraAuthorization == .denied)
        #expect(h.camera.sessionStarts.isEmpty)
        h.controller.returnToScreenLight()
        let before = h.controller.level
        h.play(Trace.drag(dx: 0, dy: -200, duration: 0.8, start: h.now))
        #expect(h.controller.level.intensity > before.intensity)
    }

    // S02, S03, S05
    @Test func backgroundReleasesHardwareAndForegroundReacquiresNothing() {
        let h = Harness()
        h.runningInspection()
        h.controller.sceneWillResignActive()
        h.controller.sceneDidEnterBackground()
        #expect(h.camera.lastTorch == .some(nil) && h.camera.sessionStops == 1)
        let torchCount = h.camera.torchRequests.count, starts = h.camera.sessionStarts.count
        h.controller.sceneWillEnterForeground()
        h.controller.sceneDidBecomeActive()
        #expect(h.camera.torchRequests.count == torchCount)
        #expect(h.camera.sessionStarts.count == starts)
        #expect(h.controller.mode == .inspection && !h.tools.sessionRequested)   // view offers Resume
        h.tools.resumeSession()                                  // explicit user action
        #expect(h.camera.sessionStarts.count == starts + 1)
        #expect(!h.tools.torchOn)                                // torch stays off until asked
    }

    @Test func interruptionTurnsTorchOffAndEndDoesNotRelight() {
        let h = Harness()
        h.runningInspection()
        h.tools.handle(.sessionInterrupted(.inUseByAnotherApp))
        #expect(!h.tools.torchOn && h.camera.lastTorch == .some(nil))
        #expect(h.camera.sessionStops == 1 && !h.tools.sessionRequested)    // no silent auto-resume
        let n = h.camera.torchRequests.count, starts = h.camera.sessionStarts.count
        h.tools.handle(.sessionInterruptionEnded)
        #expect(h.camera.torchRequests.count == n && h.camera.sessionStarts.count == starts)
        h.tools.resumeSession()                                             // explicit
        #expect(h.camera.sessionStarts.count == starts + 1)
    }

    @Test func torchModeBackgroundTurnsTorchOff() {
        let h = Harness()
        h.controller.enterTorch()
        h.controller.sceneWillResignActive(); h.controller.sceneDidEnterBackground()
        #expect(!h.tools.torchOn && h.camera.lastTorch == .some(nil))
        h.controller.sceneWillEnterForeground(); h.controller.sceneDidBecomeActive()
        #expect(!h.tools.torchOn && h.controller.mode == .torch)
    }

    @Test func terminationTurnsTorchOffAndStopsSession() {
        let h = Harness()
        h.runningInspection()
        h.controller.appWillTerminate()
        #expect(h.camera.lastTorch == .some(nil) && h.camera.sessionStops == 1)
    }

    // S07
    @Test func displayBrightnessFollowsModeAndIsRestoredOnLeaving() {
        let h = Harness(systemBrightness: 0.7)
        h.runningInspection()
        #expect(abs(h.driver.brightness - h.tools.prefs.previewBrightness) < 1e-9)
        h.tools.setPreviewBrightness(0.3)
        #expect(abs(h.driver.brightness - 0.3) < 1e-9)
        h.controller.returnToScreenLight()
        #expect(abs(h.driver.brightness - h.controller.screenLightOutput.hardwareBrightness) < 1e-9)
        h.controller.sceneWillResignActive(); h.controller.sceneDidEnterBackground()
        #expect(h.driver.brightness == 0.7)
    }

    @Test func keepAwakeFollowsTheActiveTool() {
        let h = Harness()
        h.controller.enterTorch()
        #expect(h.driver.idleTimerDisabled)
        h.tools.setTorchOn(false)
        #expect(!h.driver.idleTimerDisabled)                    // dark torch screen may sleep
        h.runningInspection()
        #expect(h.driver.idleTimerDisabled)
    }

    // B09: hardware without a torch (many iPads) still offers inspection; torch is never driven.
    @Test func deviceWithoutTorchDegradesGracefully() {
        let h = Harness(camera: FakeCameraDriver(capabilities: FakeCameraDriver.iPadNoTorch, camera: .authorized))
        #expect(!h.tools.torchSupported && h.tools.inspectionSupported)
        h.controller.enterTorch()
        #expect(h.controller.mode == .screenLight && h.tools.notice != nil)
        h.runningInspection()
        h.play(Trace.doubleTap(start: h.now))
        #expect(h.camera.torchRequests.isEmpty)
    }

    @Test func deviceWithoutCameraOffersNoTools() {
        let h = Harness(camera: FakeCameraDriver(capabilities: .none))
        h.controller.enterInspection()
        #expect(h.controller.mode == .screenLight)
    }

    @Test func toolPreferencesPersistButModeDoesNot() {
        let h = Harness()
        h.controller.enterTorch()
        h.tools.setTorchIntensity(0.8)
        h.wait(1)
        let saved = h.store.state!
        #expect(saved.tools.torchIntensity == 0.8)
        let relaunch = Harness(state: saved)
        #expect(relaunch.controller.mode == .screenLight && !relaunch.tools.torchOn)
        #expect(relaunch.camera.torchRequests.isEmpty)
    }
}

/// Rear torch gestures and limits (T02–T07).
@MainActor
@Suite("Tools: rear torch")
struct TorchTests {
    // T02
    @Test func verticalSwipeAdjustsTorchHorizontalDoesNothing() {
        let h = Harness()
        h.controller.enterTorch()
        h.play(Trace.drag(dx: 0, dy: -150, duration: 1, start: h.now))
        #expect(h.tools.prefs.torchIntensity > 0.5)
        let i = h.tools.prefs.torchIntensity, color = h.controller.level
        let n = h.camera.torchRequests.count
        h.play(Trace.drag(dx: 200, dy: 0, duration: 1, start: h.now))
        #expect(h.tools.prefs.torchIntensity == i && h.controller.level == color)
        #expect(h.camera.torchRequests.count == n)
    }

    // T03
    @Test func flicksReachPermittedEndpoints() {
        let h = Harness()
        h.controller.enterTorch()
        h.play(Trace.drag(dx: 0, dy: -200, duration: 0.1, start: h.now))
        #expect(h.tools.prefs.torchIntensity == 1)
        h.play(Trace.drag(dx: 0, dy: 200, duration: 0.1, start: h.now + 0.5))
        #expect(h.tools.prefs.torchIntensity == ToolPreferences.torchIntensityRange.lowerBound)
        #expect(h.camera.lastTorch == .some(ToolPreferences.torchIntensityRange.lowerBound))  // never 0 = off
    }

    // T04
    @Test func doubleTapTogglesTorch() {
        let h = Harness()
        h.controller.enterTorch()
        h.play(Trace.doubleTap(start: h.now))
        #expect(!h.tools.torchOn)
        h.play(Trace.doubleTap(start: h.now + 0.6))
        #expect(h.tools.torchOn)
    }

    @Test func swipeWhileTorchOffDoesNotRelight() {
        let h = Harness()
        h.controller.enterTorch()
        h.tools.setTorchOn(false)
        h.play(Trace.drag(dx: 0, dy: -200, duration: 0.1, start: h.now))
        #expect(!h.tools.torchOn && h.camera.lastTorch == .some(nil))
    }

    // T05
    @Test func singleTapRevealsIndicatorsThatFade() {
        let h = Harness()
        h.controller.enterTorch()
        h.wait(3)
        #expect(!h.tools.indicatorsVisible)
        h.play(Trace.tap(start: h.now))
        #expect(h.tools.indicatorsVisible)
        h.wait(ToolController.controlsHold + 0.4)
        #expect(!h.tools.indicatorsVisible)
        #expect(h.tools.torchOn)                                // a single tap never toggles
    }

    @Test func longPressOpensMenuWithoutChangingTorch() {
        let h = Harness()
        h.controller.enterTorch()
        let n = h.camera.torchRequests.count
        h.play(Trace.hold(start: h.now, duration: 0.9))
        #expect(h.controller.isMenuOpen && h.camera.torchRequests.count == n)
    }

    // T07, S06
    @Test func thermalPolicyCapsThenTurnsOff() {
        let h = Harness()
        h.controller.enterTorch()
        h.tools.setTorchIntensity(1)
        h.tools.handle(.thermalChanged(.serious))
        #expect(h.camera.lastTorch == .some(0.5) && h.tools.notice != nil)
        h.tools.handle(.thermalChanged(.critical))
        #expect(!h.tools.torchOn && h.camera.lastTorch == .some(nil))
        h.tools.setTorchOn(true)
        #expect(!h.tools.torchOn)                               // refuses while critical
        h.tools.handle(.thermalChanged(.fair))
        h.tools.setTorchOn(true)
        #expect(h.camera.lastTorch == .some(1))
    }

    @Test func hardwareUnavailabilityIsReportedAndStateFollows() {
        let h = Harness()
        h.controller.enterTorch()
        h.tools.handle(.torchChanged(effectiveLevel: nil, available: false))
        #expect(!h.tools.torchOn && h.tools.notice != nil)
    }

    @Test func effectiveLevelReadbackIsKeptSeparateFromRequest() {
        let h = Harness()
        h.controller.enterTorch()
        h.tools.handle(.torchChanged(effectiveLevel: 0.33, available: true))
        #expect(h.tools.requestedTorchLevel == 0.5 && h.tools.effectiveTorchLevel == 0.33)
        #expect(TorchPolicy.differsNoticeably(requested: 0.5, effective: 0.33))
    }

    @Test func policyIsPureAndBounded() {
        #expect(TorchPolicy.hardwareLevel(intensity: 0, thermal: .nominal) == ToolPreferences.torchIntensityRange.lowerBound)
        #expect(TorchPolicy.hardwareLevel(intensity: 5, thermal: .nominal) == 1)
        #expect(TorchPolicy.hardwareLevel(intensity: 0.9, thermal: .serious) == 0.5)
        #expect(TorchPolicy.hardwareLevel(intensity: 0.9, thermal: .critical) == nil)
    }
}

/// Inspection controls and gesture conflicts (I01–I11).
@MainActor
@Suite("Tools: inspection")
struct InspectionTests {
    // I01
    @Test func cameraPermissionIsRequestedOnlyOnDeliberateEntry() {
        let h = Harness()
        #expect(h.camera.cameraRequests == 0)
        h.controller.enterInspection()
        #expect(h.camera.cameraRequests == 1 && h.camera.sessionStarts.count == 1)
        #expect(h.camera.sessionStarts[0].1 == false)            // no audio input by default
    }

    // I02
    @Test func torchToInspectionKeepsTheTorchLit() {
        let h = Harness(camera: FakeCameraDriver(camera: .authorized))
        h.controller.enterTorch()
        h.tools.setTorchIntensity(0.7)
        let n = h.camera.torchRequests.count
        h.controller.enterInspection()
        #expect(h.tools.torchOn)
        #expect(!h.camera.torchRequests.dropFirst(n).contains(where: { $0 == nil }))
        h.controller.enterTorch()                                // and back again
        #expect(h.tools.torchOn && h.camera.sessionStops == 1)
    }

    // I03
    @Test func previewWorksWithTorchOff() {
        let h = Harness()
        h.runningInspection(torch: false)
        #expect(h.tools.sessionRunning && !h.tools.torchOn)
        h.tools.capturePhoto()
        #expect(h.camera.stills.count == 1)
    }

    // I04
    @Test func fourParametersStayIndependent() {
        let h = Harness()
        h.runningInspection()
        let brightness = h.tools.prefs.previewBrightness
        h.play(Trace.drag(dx: 0, dy: -150, duration: 1, start: h.now))     // torch
        #expect(h.tools.prefs.torchIntensity > 0.5 && h.tools.zoom == 1)
        #expect(h.tools.exposureBias == 0 && h.tools.prefs.previewBrightness == brightness)
        let torch = h.tools.prefs.torchIntensity
        h.play(Trace.drag(dx: 150, dy: 0, duration: 1, start: h.now + 0.5))  // zoom
        #expect(h.tools.zoom > 1 && h.tools.prefs.torchIntensity == torch)
        h.tools.setExposureBias(1.5)
        h.tools.setPreviewBrightness(0.2)
        #expect(h.tools.prefs.torchIntensity == torch && h.tools.exposureBias == 1.5)
        #expect(h.camera.exposureBiases == [1.5])
        #expect(abs(h.controller.output.hardwareBrightness - 0.2) < 1e-9)
    }

    // I05, I07: tap focuses after the double-tap window; a double tap never focuses.
    @Test func tapFocusesButDoubleTapOnlyTogglesTorch() {
        let h = Harness()
        h.runningInspection()
        h.play(Trace.tap(at: Point(100, 200), start: h.now))
        #expect(h.camera.focusPoints.isEmpty)                     // deferred
        h.wait(0.5)
        #expect(h.camera.focusPoints == [Point(100, 200)] && h.tools.focusIndicator != nil)
        h.play(Trace.doubleTap(at: Point(250, 400), start: h.now + 1))
        h.wait(1)
        #expect(h.camera.focusPoints.count == 1)
        #expect(!h.tools.torchOn)
    }

    // I06
    @Test func focusExposureLockAndTapUnlocks() {
        let h = Harness()
        h.runningInspection()
        h.tools.setFocusExposureLocked(true)
        #expect(h.camera.lockChanges == [true] && h.tools.focusExposureLocked)
        h.play(Trace.tap(start: h.now)); h.wait(0.5)
        #expect(!h.tools.focusExposureLocked && h.camera.focusPoints.count == 1)
    }

    // I07: pinch zooms; the second finger blocks the engine, so the torch never changes.
    @Test func pinchZoomsAndNeverTouchesTorch() {
        let h = Harness()
        h.runningInspection()
        let torch = h.camera.torchRequests.count
        let t = h.now
        h.play([.began(Point(150, 400), time: t, touchCount: 1, size: Trace.size),
                .moved(Point(150, 380), time: t + 0.02, touchCount: 2),
                .moved(Point(150, 300), time: t + 0.1, touchCount: 2)])
        h.tools.pinch(scale: 1, phase: .began)
        h.tools.pinch(scale: 2.5, phase: .changed)
        h.tools.pinch(scale: 2.5, phase: .ended)
        h.play([.ended(Point(150, 300), time: t + 0.2, remainingTouches: 1),
                .ended(Point(150, 300), time: t + 0.25, remainingTouches: 0)])
        #expect(abs(h.tools.zoom - 2.5) < 1e-9)
        #expect(h.camera.torchRequests.count == torch)
    }

    @Test func zoomIsClampedToHardwareRange() {
        let h = Harness()
        h.runningInspection()
        h.tools.setZoom(50)
        #expect(h.tools.zoom == 10)
        h.tools.setZoom(0.2)
        #expect(h.tools.zoom == 1)
        #expect(ZoomMapping.zoom(from: 1, delta: 1, min: 1, max: 10) == 10)
        #expect(abs(ZoomMapping.fraction(of: sqrt(10), min: 1, max: 10) - 0.5) < 1e-9)
    }

    // I08, I09, I10
    @Test func freezeNeverSavesAndCanBeSavedExplicitly() {
        let h = Harness()
        h.runningInspection()
        h.tools.freeze()
        let still = h.camera.stills.last!
        #expect(still.1 == .freeze)
        h.tools.handle(.stillCaptured(still.0, .freeze))
        #expect(h.tools.frozen == .frozen(still.0) && h.media.saves.isEmpty)
        h.play(Trace.drag(dx: 150, dy: 0, duration: 1, start: h.now))     // no camera zoom while frozen
        #expect(h.tools.zoom == 1)
        h.media.deferCompletion = true
        h.tools.saveFrozen()
        #expect(h.media.saves.map(\.0) == [still.0])
        h.tools.returnToLive()                                      // while the save is in flight
        #expect(h.tools.frozen == nil && h.media.discards.isEmpty)    // never discarded mid-save
        h.media.completeHeld(.saved)
        #expect(h.tools.media.isEmpty)
    }

    @Test func unfreezingDiscardsTheTransientStill() {
        let h = Harness()
        h.runningInspection()
        h.tools.freeze()
        let id = h.camera.stills.last!.0
        h.tools.handle(.stillCaptured(id, .freeze))
        h.tools.returnToLive()
        #expect(h.media.discards == [id] && h.media.saves.isEmpty)
    }

    @Test func frozenFrameSurvivesBackgroundingAndLiveResumesExplicitly() {
        let h = Harness()
        h.runningInspection()
        h.tools.freeze()
        let id = h.camera.stills.last!.0
        h.tools.handle(.stillCaptured(id, .freeze))
        h.controller.sceneWillResignActive(); h.controller.sceneDidEnterBackground()
        h.controller.sceneWillEnterForeground(); h.controller.sceneDidBecomeActive()
        #expect(h.tools.frozen == .frozen(id))
        let starts = h.camera.sessionStarts.count
        h.tools.returnToLive()
        #expect(h.camera.sessionStarts.count == starts + 1)
    }
}

/// Photo and video capture, permissions and media recovery (P01–P06, V01–V08).
@MainActor
@Suite("Tools: capture and media")
struct CaptureTests {
    // P01, P05
    @Test func photoIsCapturedAndSaved() {
        let h = Harness()
        h.runningInspection()
        h.tools.capturePhoto()
        let (id, purpose) = h.camera.stills.last!
        #expect(purpose == .save && h.tools.captureCount == 1)
        h.tools.handle(.stillCaptured(id, .save))
        #expect(h.media.saves.map(\.0) == [id])
        #expect(h.tools.media.isEmpty && h.tools.notice?.text.contains("saved") == true)
    }

    // P03: capturing never changes the torch request.
    @Test func captureDoesNotTouchTheTorch() {
        let h = Harness()
        h.runningInspection()
        let n = h.camera.torchRequests.count
        h.tools.capturePhoto()
        h.tools.handle(.stillCaptured(h.camera.stills.last!.0, .save))
        #expect(h.camera.torchRequests.count == n && h.tools.torchOn)
    }

    // P06: denial and failure keep the item with retry/discard.
    @Test func saveDenialKeepsItemForRetryOrDiscard() {
        let h = Harness()
        h.runningInspection()
        h.media.nextResult = .denied
        h.tools.capturePhoto()
        let id = h.camera.stills.last!.0
        h.tools.handle(.stillCaptured(id, .save))
        guard case .failed = h.tools.media.first?.state else { Issue.record("expected failed"); return }
        #expect(h.media.discards.isEmpty)
        h.media.nextResult = .saved
        h.tools.retrySave(id: id)
        #expect(h.tools.media.isEmpty && h.media.saves.count == 2)
    }

    @Test func discardIsExplicit() {
        let h = Harness()
        h.runningInspection()
        h.media.nextResult = .failed("Disk full")
        h.tools.capturePhoto()
        let id = h.camera.stills.last!.0
        h.tools.handle(.stillCaptured(id, .save))
        #expect(h.tools.media.first?.state == .failed("Disk full"))
        h.tools.discardMedia(id: id)
        #expect(h.tools.media.isEmpty && h.media.discards == [id])
    }

    @Test func unsavedMediaFromEarlierRunIsOfferedAgain() {
        let id = UUID()
        let h = Harness(pendingMedia: [(id, .video)])
        #expect(h.tools.media.map(\.id) == [id])
        #expect(h.media.discards.isEmpty)
    }

    @Test func failedCaptureLeavesNothingBehind() {
        let h = Harness()
        h.runningInspection()
        h.tools.capturePhoto()
        h.tools.handle(.stillFailed(h.camera.stills.last!.0, "Camera busy"))
        #expect(h.tools.media.isEmpty && h.tools.notice != nil)
    }

    // V01, V02, V03, V06
    @Test func recordingStartsStopsTimesAndSaves() {
        let h = Harness()
        h.runningInspection()
        let torch = h.camera.torchRequests.count
        h.tools.toggleRecording()
        let id = h.camera.recordingStarts.last!.0
        h.tools.handle(.recordingStarted(id))
        h.clock.advance(12)
        #expect(abs((h.tools.recordingElapsed ?? 0) - 12) < 1e-9)
        h.play(Trace.drag(dx: 0, dy: -100, duration: 1, start: h.now))   // torch adjust during recording
        #expect(h.tools.recording.isActive)                              // gestures never stop it
        h.tools.toggleRecording()
        #expect(h.tools.recording == .finishing(id) && h.camera.recordingStops == 1)
        h.tools.handle(.recordingFinished(id, .complete))
        #expect(h.tools.recording == .idle && h.media.saves.map(\.1) == [.video])
        #expect(!h.camera.torchRequests.dropFirst(torch).contains(where: { $0 == nil }))
    }

    // V04
    @Test func silentRecordingNeedsNoMicrophone() {
        let h = Harness()
        h.runningInspection()
        h.tools.startRecording()
        #expect(h.camera.recordingStarts.last!.1 == false && h.camera.microphoneRequests == 0)
    }

    // V05
    @Test func enablingSoundAsksOnceAndRecordsAudio() {
        let h = Harness()
        h.runningInspection()
        h.tools.setRecordAudio(true)
        #expect(h.camera.microphoneRequests == 1 && h.tools.prefs.recordAudio)
        #expect(h.camera.reconfigurations.last?.1 == true)
        h.tools.startRecording()
        #expect(h.camera.recordingStarts.last!.1 == true)
    }

    @Test func microphoneDenialStillAllowsSilentVideo() {
        let h = Harness()
        h.camera.grantMicrophone = false
        h.runningInspection()
        h.tools.setRecordAudio(true)
        #expect(!h.tools.prefs.recordAudio && h.tools.notice != nil)
        h.tools.startRecording()
        #expect(h.camera.recordingStarts.last!.1 == false)
    }

    // V07
    @Test func interruptedRecordingIsStillSavedAndExplained() {
        let h = Harness()
        h.runningInspection()
        h.tools.startRecording()
        let id = h.camera.recordingStarts.last!.0
        h.tools.handle(.recordingStarted(id))
        h.tools.handle(.recordingFinished(id, .interrupted("phone call")))
        #expect(h.media.saves.map(\.0) == [id])
        #expect(h.tools.notice?.text.contains("phone call") == true)
    }

    // V08
    @Test func failedRecordingSaveIsKept() {
        let h = Harness()
        h.runningInspection()
        h.media.nextResult = .failed("Not enough storage")
        h.tools.startRecording()
        let id = h.camera.recordingStarts.last!.0
        h.tools.handle(.recordingFinished(id, .complete))
        #expect(h.tools.media.first?.kind == .video)
        #expect(h.tools.media.first?.state == .failed("Not enough storage"))
    }

    @Test func backgroundFinalisesRecording() {
        let h = Harness()
        h.runningInspection()
        h.tools.startRecording()
        let id = h.camera.recordingStarts.last!.0
        h.tools.handle(.recordingStarted(id))
        h.controller.sceneWillResignActive(); h.controller.sceneDidEnterBackground()
        #expect(h.camera.recordingStops == 1 && h.tools.recording == .finishing(id))
    }

    @Test func qualityChangeIsRefusedWhileRecording() {
        let h = Harness()
        h.runningInspection()
        h.tools.setVideoQuality(.uhd4K)
        #expect(h.camera.reconfigurations.last?.0 == .uhd4K)
        h.tools.startRecording()
        h.tools.setVideoQuality(.hd720)
        #expect(h.tools.prefs.videoQuality == .uhd4K)
    }

    @Test func unsupportedQualityFallsBack() {
        var state = PersistedState()
        state.tools.videoQuality = .uhd4K
        let h = Harness(state: state, camera: FakeCameraDriver(capabilities: FakeCameraDriver.iPadNoTorch, camera: .authorized))
        #expect(h.tools.effectiveVideoQuality == .hd1080)
    }
}

/// Recognition workflow (R01–R04, R10).
@MainActor
@Suite("Tools: recognition workflow")
struct RecognitionWorkflowTests {
    private func line(_ t: String, _ c: Double = 0.9, y: Double) -> RecognizedLine {
        RecognizedLine(text: t, confidence: c, box: NormalizedRect(x: 0.1, y: y, width: 0.5, height: 0.04))
    }

    // R02: from live (freezes first so the analysed frame is visible) and from frozen.
    @Test func recognitionFromLiveFreezesThenRecognizes() {
        let h = Harness()
        h.runningInspection()
        h.recognizer.textResult = .success(TextRecognitionResult(lines: [line("MODEL WX-200", y: 0.6)]))
        h.tools.recognize(.text)
        #expect(h.tools.recognition == .preparing(.text))
        let id = h.camera.stills.last!.0
        h.tools.handle(.stillCaptured(id, .freeze))
        #expect(h.recognizer.textRequests == [id])
        guard case let .text(r) = h.tools.recognition else { Issue.record("no result"); return }
        #expect(r.text == "MODEL WX-200" && h.media.saves.isEmpty)
        h.tools.dismissRecognition()
        h.tools.recognize(.codes)                                  // reuses the same frozen frame
        #expect(h.recognizer.codeRequests == [id] && h.camera.stills.count == 1)
    }

    // R04
    @Test func emptyAndFailedResultsAreExplained() {
        let h = Harness()
        h.runningInspection()
        h.tools.recognize(.text)
        h.tools.handle(.stillCaptured(h.camera.stills.last!.0, .freeze))
        guard case let .failed(kind, msg) = h.tools.recognition else { Issue.record("expected failure"); return }
        #expect(kind == .text && msg.contains("No text"))
        h.recognizer.codesResult = .failure(RecognitionError("Vision failed"))
        h.tools.recognize(.codes)
        #expect(h.tools.recognition == .failed(.codes, "Vision failed"))
    }

    // R10
    @Test func leavingCancelsRecognition() {
        let h = Harness()
        h.runningInspection()
        h.recognizer.deferCompletion = true
        h.tools.recognize(.text)
        h.tools.handle(.stillCaptured(h.camera.stills.last!.0, .freeze))
        #expect(h.tools.recognition == .running(.text))
        h.controller.returnToScreenLight()
        #expect(h.recognizer.cancels == 1 && h.tools.recognition == .idle)
        h.recognizer.textResult = .success(TextRecognitionResult(lines: [line("late", y: 0.5)]))
        h.recognizer.completeHeldText()                          // late result is ignored
        #expect(h.tools.recognition == .idle)
    }

    @Test func noRecognitionWhileRecording() {
        let h = Harness()
        h.runningInspection()
        h.tools.startRecording()
        h.tools.recognize(.text)
        h.tools.freeze()
        #expect(h.tools.recognition == .idle && h.camera.stills.isEmpty)
    }
}

/// Regressions found by the independent core review (2026-12-07).
@MainActor
@Suite("Tools: review regressions")
struct ToolReviewRegressionTests {
    // I07: second touch-down inside the window but release after the first tap's deadline.
    @Test func lateSecondReleaseOfADoubleTapNeverFocuses() {
        let h = Harness()
        h.runningInspection()
        h.play(Trace.doubleTap(start: h.now, gap: 0.25))
        h.wait(1)
        #expect(h.camera.focusPoints.isEmpty)
        #expect(!h.tools.torchOn)                                  // and it did toggle
    }

    @Test func reenteringInspectionKeepsCameraState() {
        let h = Harness()
        h.runningInspection()
        h.tools.setZoom(4)
        h.tools.setExposureBias(1)
        let starts = h.camera.sessionStarts.count
        h.controller.enterInspection()
        #expect(h.tools.zoom == 4 && h.tools.exposureBias == 1)
        #expect(h.camera.sessionStarts.count == starts)
    }

    @Test func recordingStuckInStartingIsClearedBySessionFailure() {
        let h = Harness()
        h.runningInspection()
        h.tools.startRecording()
        h.tools.handle(.sessionFailed("camera stopped"))         // no finish event ever arrives
        #expect(h.tools.recording == .idle)
        h.tools.resumeSession()
        h.tools.handle(.sessionRunning(true))
        h.tools.startRecording()
        #expect(h.camera.recordingStarts.count == 2)
    }

    @Test func unreportedFinishDoesNotBlockTheNextSession() {
        let h = Harness()
        h.runningInspection()
        h.tools.startRecording()
        let first = h.camera.recordingStarts.last!.0
        h.tools.handle(.recordingStarted(first))
        h.controller.sceneWillResignActive(); h.controller.sceneDidEnterBackground()
        h.controller.sceneWillEnterForeground(); h.controller.sceneDidBecomeActive()
        h.tools.resumeSession()
        #expect(h.tools.recording == .idle)
        h.tools.handle(.recordingFinished(first, .interrupted("the camera was interrupted")))  // late
        #expect(h.media.saves.map(\.0) == [first])
    }

    @Test func terminationDiscardsTheTransientFrozenStill() {
        let h = Harness()
        h.runningInspection()
        h.tools.freeze()
        let id = h.camera.stills.last!.0
        h.tools.handle(.stillCaptured(id, .freeze))
        h.controller.appWillTerminate()
        #expect(h.media.discards == [id])
    }

    @Test func pausedInspectionLetsTheScreenSleep() {
        let h = Harness()
        h.runningInspection(torch: false)
        #expect(h.driver.idleTimerDisabled)
        h.controller.sceneWillResignActive(); h.controller.sceneDidEnterBackground()
        h.controller.sceneWillEnterForeground(); h.controller.sceneDidBecomeActive()
        #expect(!h.tools.sessionRequested && !h.driver.idleTimerDisabled)
        h.tools.resumeSession()
        #expect(h.driver.idleTimerDisabled)
    }

    @Test func sleepTimerExpiryTurnsTheTorchOff() {
        let h = Harness()
        h.controller.updateSettings { $0.timerMinutes = 1; $0.timerFade = false }
        h.controller.startTimer()
        h.controller.enterTorch()
        #expect(h.tools.torchOn)
        h.wait(61)
        #expect(!h.tools.torchOn && h.camera.lastTorch == .some(nil))
        #expect(!h.driver.idleTimerDisabled)
    }

    // V01 / I07: ordinary gestures never stop an active recording.
    @Test func gesturesNeverStopARecording() {
        let h = Harness()
        h.runningInspection()
        h.tools.startRecording()
        let id = h.camera.recordingStarts.last!.0
        h.tools.handle(.recordingStarted(id))
        h.play(Trace.doubleTap(start: h.now))
        h.play(Trace.drag(dx: 120, dy: -120, duration: 0.5, start: h.now + 0.6))
        h.tools.pinch(scale: 1, phase: .began); h.tools.pinch(scale: 2, phase: .changed); h.tools.pinch(scale: 2, phase: .ended)
        h.play(Trace.hold(start: h.now + 0.5, duration: 0.9))      // long press → menu
        #expect(h.controller.isMenuOpen)
        #expect(h.tools.recording == .recording(id, startedAt: h.tools.recordingElapsed.map { h.clock.uptime - $0 } ?? 0))
        #expect(h.camera.recordingStops == 0)
    }
}

/// Brightness re-assertion edge cases from the review (D-08 b).
@MainActor
@Suite("Brightness: re-assertion edge cases")
struct ReassertionEdgeCaseTests {
    @Test func riseInsideEchoGraceIsRecheckedAfterTheGrace() {
        let h = Harness(systemBrightness: 0.5)
        let target = h.controller.output.hardwareBrightness
        h.clock.advance(0.2)                                       // still inside the 0.75 s grace
        h.driver.externalChange(to: 0.9); h.controller.systemBrightnessChanged()
        #expect(h.driver.brightness == 0.9)                        // not fought immediately
        h.wait(1)
        #expect(abs(h.driver.brightness - target) < 1e-9)          // re-asserted after the grace
        h.controller.sceneWillResignActive(); h.controller.sceneDidEnterBackground()
        #expect(h.driver.brightness == 0.9)                        // baseline followed the system
    }

    @Test func rampEchoInsideGraceCausesNoExtraWrite() {
        let h = Harness(systemBrightness: 0.5)
        let n = h.driver.writes.count
        let target = h.controller.output.hardwareBrightness
        h.clock.advance(0.1)
        h.driver.externalChange(to: 0.3); h.controller.systemBrightnessChanged()   // ramp readback
        h.driver.externalChange(to: target)                        // ramp completes, no notification
        h.wait(1)
        #expect(h.driver.writes.count == n)
    }

    @Test func pendingReassertionIsCancelledWhenTheSceneGoesInactive() {
        let h = Harness(systemBrightness: 0.5)
        h.clock.advance(2)
        h.driver.externalChange(to: 0.8); h.controller.systemBrightnessChanged()    // re-asserted now
        h.clock.advance(1)
        h.driver.externalChange(to: 0.85); h.controller.systemBrightnessChanged()   // scheduled
        h.clock.advance(0.3)
        h.controller.sceneWillResignActive()                                       // Control Center
        let n = h.driver.writes.count
        h.wait(3)
        #expect(h.driver.writes.count == n)
    }
}
