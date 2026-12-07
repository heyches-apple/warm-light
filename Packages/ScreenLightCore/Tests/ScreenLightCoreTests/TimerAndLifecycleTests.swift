import Testing
@testable import ScreenLightCore

@Suite("Sleep timer model")
struct SleepTimerModelTests {
    @Test func fadeIsMonotonicAndBounded() {
        let t = SleepTimer(startedAt: 0, duration: 1800, fadeDuration: 300)
        #expect(t.fadeFactor(at: 0) == 1)
        #expect(t.fadeFactor(at: 1499) == 1)
        var prev = 1.0
        for s in stride(from: 1500.0, through: 1800, by: 1) {
            let f = t.fadeFactor(at: s)
            #expect(f <= prev && f >= 0)
            prev = f
        }
        #expect(t.fadeFactor(at: 1800) == 0)
        #expect(t.isExpired(at: 1800) && !t.isExpired(at: 1799.999))
    }

    @Test func fadeLongerThanDurationIsClamped() {
        let t = SleepTimer(startedAt: 0, duration: 60, fadeDuration: 600)
        #expect(t.fadeDuration == 60)
    }
}

/// G14, G15, G16, G17, G19
@MainActor
@Suite("Controller: timer, lifecycle, brightness ownership, keep-awake")
struct TimerAndLifecycleTests {
    // G14
    @Test func timerStartsCancelsAndExpiresOff() {
        var s = PersistedState(); s.settings.timerMinutes = 10; s.settings.timerFade = false
        let h = Harness(state: s)
        h.controller.startTimer()
        #expect(h.controller.timerRemaining == 600)
        h.controller.cancelTimer()
        #expect(h.controller.timer == nil)
        h.controller.startTimer()
        h.wait(599)
        #expect(h.controller.isOn)
        h.wait(1.2)
        #expect(!h.controller.isOn)
        #expect(h.controller.timer == nil)
        #expect(!h.driver.idleTimerDisabled)              // keep-awake released on expiry
        #expect(h.controller.renderColor == .black)
    }

    @Test func fadeIsMonotonicAndDoesNotOverwriteSavedIntensity() {
        var s = PersistedState(); s.settings.timerMinutes = 30; s.settings.timerFadeMinutes = 5
        s.lastLevel = LightLevel(intensity: 0.6, colorPosition: 0.4)
        let h = Harness(state: s)
        h.controller.startTimer()
        h.wait(25 * 60 - 1)
        #expect(h.controller.fadeFactor == 1)
        var prevOutput = h.controller.output.hardwareBrightness + h.controller.output.pixelScale
        var prevFactor = 1.0
        for _ in 0..<290 {
            h.wait(1)
            let o = h.controller.output
            #expect(h.controller.fadeFactor <= prevFactor)
            #expect(o.hardwareBrightness + o.pixelScale <= prevOutput + 1e-12)
            prevFactor = h.controller.fadeFactor
            prevOutput = o.hardwareBrightness + o.pixelScale
        }
        #expect(h.controller.fadeFactor < 0.05)
        #expect(h.controller.level.intensity == 0.6)       // selected value untouched
        h.wait(15)
        #expect(!h.controller.isOn)
        h.wait(1)
        h.controller.flushSave()
        #expect(h.store.state.map { $0.lastLevel.intensity } ?? 0.6 == 0.6)
        h.controller.setOn(true)
        #expect(h.controller.effectiveIntensity == 0.6)
    }

    // G15
    @Test func returningAfterExpiryInBackgroundDoesNotRelight() {
        var s = PersistedState(); s.settings.timerMinutes = 5; s.settings.timerFade = false
        let h = Harness(state: s)
        h.controller.startTimer()
        h.controller.sceneWillResignActive()
        h.controller.sceneDidEnterBackground()
        h.clock.sleepDevice(10 * 60)                      // device asleep: only continuous clock moves
        let writesBefore = h.driver.writes
        h.controller.sceneWillEnterForeground()
        #expect(!h.controller.isOn)
        #expect(h.controller.renderColor == .black)
        // The only write on return is the "off" hardware level, never the old light level.
        #expect(Array(h.driver.writes.dropFirst(writesBefore.count)).allSatisfy { $0 == 0 })
        h.controller.sceneDidBecomeActive()
        #expect(!h.controller.isOn)
    }

    @Test func timerContinuesWhileBackgroundedAndIsStillRunningIfNotExpired() {
        var s = PersistedState(); s.settings.timerMinutes = 30; s.settings.timerFade = false
        let h = Harness(state: s)
        h.controller.startTimer()
        h.controller.sceneWillResignActive(); h.controller.sceneDidEnterBackground()
        h.clock.sleepDevice(600)
        h.controller.sceneWillEnterForeground(); h.controller.sceneDidBecomeActive()
        #expect(h.controller.isOn)
        #expect(abs((h.controller.timerRemaining ?? 0) - 1200) < 1e-6)
    }

    // G16
    @Test func baselineCapturedAndRestoredOnBackground() {
        let h = Harness(systemBrightness: 0.7)
        #expect(h.driver.brightness == h.controller.output.hardwareBrightness)
        h.controller.sceneWillResignActive()
        h.controller.sceneDidEnterBackground()
        #expect(h.driver.brightness == 0.7)
    }

    @Test func externallyChangedBaselineIsRecapturedNotStale() {
        let h = Harness(systemBrightness: 0.7)
        h.controller.sceneWillResignActive(); h.controller.sceneDidEnterBackground()
        h.driver.externalChange(to: 0.3)                  // user changes brightness elsewhere
        h.controller.sceneWillEnterForeground(); h.controller.sceneDidBecomeActive()
        h.controller.sceneWillResignActive(); h.controller.sceneDidEnterBackground()
        #expect(h.driver.brightness == 0.3)               // not the stale 0.7
    }

    @Test func restoreHappensExactlyOncePerSession() {
        let h = Harness(systemBrightness: 0.7)
        h.controller.sceneWillResignActive()
        h.controller.sceneDidEnterBackground()
        let n = h.driver.writes.count
        h.controller.appWillTerminate()
        #expect(h.driver.writes.count == n)
    }

    @Test func externalDecreaseWhileActiveIsRespectedNotFought() {
        var state = PersistedState()
        state.lastLevel = LightLevel(intensity: 0.8, colorPosition: 0.5)
        let h = Harness(state: state, systemBrightness: 0.7)
        h.clock.advance(2)
        h.driver.externalChange(to: 0.3)
        h.controller.systemBrightnessChanged()
        let n = h.driver.writes.count
        h.wait(3)
        h.controller.startTimer(); h.controller.cancelTimer()      // non-user output refresh
        #expect(h.driver.writes.count == n)               // no fighting a dimmer screen
        h.play(Trace.drag(dx: 0, dy: -100, duration: 1, start: h.clock.uptime + 0.1))
        #expect(h.driver.writes.count > n)               // user adjustment resumes ownership
        h.controller.sceneWillResignActive(); h.controller.sceneDidEnterBackground()
        #expect(h.driver.brightness == 0.3)               // external value became the baseline
    }

    // D-08 risk (b): auto-brightness must not leave the light brighter than chosen.
    @Test func autoBrightnessRiseWhileActiveIsCounteredAndBecomesBaseline() {
        let h = Harness(systemBrightness: 0.7)
        let target = h.controller.output.hardwareBrightness
        h.clock.advance(2)
        h.driver.externalChange(to: 0.9)
        h.controller.systemBrightnessChanged()
        #expect(abs(h.driver.brightness - target) < 1e-9)     // light re-asserted
        h.controller.sceneWillResignActive(); h.controller.sceneDidEnterBackground()
        #expect(h.driver.brightness == 0.9)                  // leaving restores the system's new level
    }

    @Test func riseReassertionIsRateLimitedAndCompletedByDeadline() {
        let h = Harness(systemBrightness: 0.5)
        let target = h.controller.output.hardwareBrightness
        h.clock.advance(2)
        h.driver.externalChange(to: 0.8); h.controller.systemBrightnessChanged()
        let n = h.driver.writes.count
        h.clock.advance(1)                                       // outside echo grace, inside interval
        h.driver.externalChange(to: 0.85); h.controller.systemBrightnessChanged()
        #expect(h.driver.writes.count == n)                     // no second write yet
        #expect(h.controller.nextDeadline != nil)
        h.wait(1.5)                                             // deadline fires
        #expect(h.driver.writes.count == n + 1)
        #expect(abs(h.driver.brightness - target) < 1e-9)
    }

    @Test func riseWhileInactiveIsNotCounteredUntilReturn() {
        let h = Harness(systemBrightness: 0.5)
        h.clock.advance(2)
        h.controller.sceneWillResignActive()                    // e.g. Control Center open
        let n = h.driver.writes.count
        h.driver.externalChange(to: 0.9); h.controller.systemBrightnessChanged()
        #expect(h.driver.writes.count == n)                     // user is operating the slider
    }

    @Test func ownWriteEchoIsNotTreatedAsExternal() {
        let h = Harness(systemBrightness: 0.7)
        h.controller.systemBrightnessChanged()
        h.controller.sceneWillResignActive(); h.controller.sceneDidEnterBackground()
        #expect(h.driver.brightness == 0.7)
    }

    // G17
    @Test func interruptionDoesNotBrightenVisibleLight() {
        let h = Harness(systemBrightness: 0.8)            // baseline brighter than our dim light
        let ours = h.driver.brightness
        h.controller.sceneWillResignActive()              // e.g. incoming-call banner
        #expect(h.driver.brightness == ours)
        h.controller.sceneDidBecomeActive()
        #expect(h.driver.brightness == ours)
        #expect(h.controller.isOn && h.controller.displayActive)
    }

    @Test func interruptionRestoresDimmerBaselineImmediately() {
        var s = PersistedState(); s.lastLevel = LightLevel(intensity: 1, colorPosition: 1)
        let h = Harness(state: s, systemBrightness: 0.2)
        h.controller.sceneWillResignActive()
        #expect(h.driver.brightness == 0.2)
        h.controller.sceneDidBecomeActive()
        #expect(h.driver.brightness == 1)
    }

    @Test func controlCenterChangeWhileInactiveBecomesBaseline() {
        let h = Harness(systemBrightness: 0.8)
        h.controller.sceneWillResignActive()
        h.clock.advance(2)                                // a human-speed slider change
        h.driver.externalChange(to: 0.6)
        h.controller.sceneDidBecomeActive()
        #expect(h.driver.brightness == h.controller.output.hardwareBrightness)
        h.controller.sceneDidEnterBackground()
        #expect(h.driver.brightness == 0.6)
    }

    @Test func backgroundRendersBlackForSnapshotAndCancelsGesture() {
        let h = Harness()
        h.controller.handleTouch(.began(Trace.center, time: 1_001, touchCount: 1, size: Trace.size))
        h.controller.sceneWillResignActive()
        h.controller.sceneDidEnterBackground()
        #expect(h.controller.renderColor == .black)
        #expect(!h.controller.gestureEngineIsTracking)
        #expect(!h.controller.metersVisible)
        h.controller.sceneWillEnterForeground()
        #expect(h.controller.renderColor != .black)
    }

    @Test func stateSurvivesInterruptionAndRotationCancel() {
        let h = Harness()
        h.play(Trace.drag(dx: 0, dy: -200, duration: 1, start: 1_001))
        let level = h.controller.level
        h.controller.handleTouch(.began(Trace.center, time: 1_003, touchCount: 1, size: Trace.size))
        h.controller.cancelGesture()                     // rotation
        h.controller.sceneWillResignActive(); h.controller.sceneDidBecomeActive()
        #expect(h.controller.level == level && h.controller.isOn)
    }

    // G19
    @Test func keepAwakeOwnership() {
        let h = Harness()
        #expect(h.driver.idleTimerDisabled)
        h.controller.setOn(false)
        #expect(!h.driver.idleTimerDisabled)
        h.controller.setOn(true)
        #expect(h.driver.idleTimerDisabled)
        h.controller.updateSettings { $0.keepAwake = false }
        #expect(!h.driver.idleTimerDisabled)
        h.controller.updateSettings { $0.keepAwake = true }
        #expect(h.driver.idleTimerDisabled)
        h.controller.sceneWillResignActive(); h.controller.sceneDidEnterBackground()
        #expect(!h.driver.idleTimerDisabled)
        h.controller.sceneWillEnterForeground()
        #expect(h.driver.idleTimerDisabled)
        h.controller.appWillTerminate()
        #expect(!h.driver.idleTimerDisabled)
    }

    @Test func wakeSchedulerIsDrivenByDeadlines() {
        let h = Harness()
        h.play(Trace.tap(start: 1_001))
        #expect(h.scheduler.requested != nil)
        h.wait(2)
        #expect(h.scheduler.requested == nil)
    }
}

@MainActor
@Suite("Brightness session edge cases")
struct BrightnessSessionTests {
    @Test func rampReadbackRightAfterWriteIsNotAdoptedAsBaseline() {
        let clock = FakeClock()
        let driver = FakeDisplayDriver(brightness: 0.8)
        let session = BrightnessSession(driver: driver, clock: clock)
        session.acquire(target: 0.1)
        driver.externalChange(to: 0.45)          // hardware still ramping toward 0.1
        session.reconcileAfterInactive(target: 0.1)
        session.relinquish(allowBrightening: true)
        #expect(driver.brightness == 0.8)
    }

    @Test func relinquishWithoutAcquireIsNoop() {
        let driver = FakeDisplayDriver(brightness: 0.4)
        let session = BrightnessSession(driver: driver, clock: FakeClock())
        #expect(!session.relinquish(allowBrightening: true))
        #expect(driver.writes.isEmpty)
    }
}

@MainActor
@Suite("Timer cancel during fade")
struct TimerCancelRecoveryTests {
    @Test func cancellingMidFadeRampsUpWithoutJump() {
        var s = PersistedState(); s.settings.timerMinutes = 10; s.settings.timerFadeMinutes = 5
        s.lastLevel = LightLevel(intensity: 0.8, colorPosition: 0.5)
        let h = Harness(state: s)
        h.controller.startTimer()
        h.wait(8 * 60)                                   // 3 of 5 fade minutes elapsed
        let faded = h.controller.fadeFactor
        #expect(faded < 0.5)
        h.controller.cancelTimer()
        #expect(h.controller.fadeFactor == faded)       // no instant jump
        var prev = faded
        for _ in 0..<25 {
            h.wait(0.1)
            #expect(h.controller.fadeFactor >= prev)
            #expect(h.controller.fadeFactor - prev < 0.1)   // gradual
            prev = h.controller.fadeFactor
        }
        #expect(h.controller.fadeFactor == 1)
        #expect(h.controller.level.intensity == 0.8)
    }
}
