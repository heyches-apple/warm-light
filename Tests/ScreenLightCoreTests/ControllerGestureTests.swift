import Testing
@testable import ScreenLightCore

/// Controller behaviour driven by traces through the full stack (G01, G04, G06–G09).
@MainActor
@Suite("Controller: gestures, meters, lock")
struct ControllerGestureTests {
    // G01
    @Test func firstLaunchIsWarmDimAmberAndOn() {
        let h = Harness()
        #expect(h.controller.level == .firstLaunch)
        #expect(h.controller.level.intensityPercent == 20)
        #expect(Spectrum.nearestLandmark(to: h.controller.level.colorPosition).id == "amber")
        #expect(h.controller.isOn && h.controller.displayActive)
        #expect(!h.controller.metersVisible && !h.controller.isMenuOpen)
    }

    @Test func launchRendersBlackUntilDisplayAcquired() {
        let h = Harness(activate: false)
        #expect(h.controller.renderColor == .black)       // launch frame cannot flash
        #expect(h.driver.writes.isEmpty)
        h.controller.sceneWillEnterForeground()
        #expect(h.driver.writes.count == 1)               // brightness written before light renders
        #expect(h.controller.renderColor != .black)
    }

    @Test func savedStateIsRestored() {
        var s = PersistedState()
        s.lastLevel = LightLevel(intensity: 0.7, colorPosition: 0.9)
        let h = Harness(state: s)
        #expect(h.controller.level == s.lastLevel)
    }

    @Test func restoreOnLaunchOffUsesConservativeDefault() {
        var s = PersistedState()
        s.lastLevel = LightLevel(intensity: 0.9, colorPosition: 1)
        s.settings.restoreOnLaunch = false
        #expect(Harness(state: s).controller.level == .firstLaunch)
    }

    // G04
    @Test func boundsClampWithoutWrapOrOvershoot() {
        let h = Harness()
        for k in 0..<6 { h.play(Trace.drag(dx: 0, dy: -600, duration: 0.5, start: 1_001 + Double(k))) }
        #expect(h.controller.level.intensity == 1)
        h.play(Trace.drag(dx: 0, dy: -600, duration: 0.5, start: 1_010))
        #expect(h.controller.level.intensity == 1)
        for k in 0..<6 { h.play(Trace.drag(dx: -400, dy: 0, duration: 0.5, start: 1_020 + Double(k))) }
        #expect(h.controller.level.colorPosition == 0)
        #expect(h.controller.level.intensity.isFinite && h.controller.level.colorPosition.isFinite)
    }

    @Test func flickJumpsToEndpointAndRespectsLimits() {
        var s = PersistedState(); s.settings.maxIntensity = 0.8; s.lastLevel = LightLevel(intensity: 0.5, colorPosition: 0.5)
        let h = Harness(state: s)
        h.play(Trace.drag(dx: 0, dy: -160, duration: 0.1, start: 1_001))
        #expect(h.controller.level.intensity == 0.8)
        h.play(Trace.drag(dx: -120, dy: 0, duration: 0.1, start: 1_002))
        #expect(h.controller.level.colorPosition == 0)
        #expect(h.haptics.played.contains(.limit))
    }

    // G06
    @Test func metersAppearOnTouchAndFadeAfterRelease() {
        let h = Harness()
        h.controller.handleTouch(.began(Trace.center, time: 1_001, touchCount: 1, size: Trace.size))
        #expect(h.controller.metersVisible)
        h.wait(0.3)
        h.controller.handleTouch(.ended(Trace.center, time: h.clock.uptime, remainingTouches: 0))
        #expect(h.controller.metersVisible)
        h.wait(0.9)
        #expect(h.controller.metersVisible)
        h.wait(0.2)
        #expect(!h.controller.metersVisible)
    }

    @Test func noStaleHideDuringActiveTouch() {
        let h = Harness()
        h.play(Trace.tap(start: 1_001))                    // schedules a hide at +1 s
        h.wait(0.5)
        h.controller.handleTouch(.began(Trace.center, time: h.clock.uptime, touchCount: 1, size: Trace.size))
        h.wait(0.59)                                       // just below long press
        h.controller.handleTouch(.moved(Point(195, 300), time: h.clock.uptime, touchCount: 1))
        h.wait(1.5)                                        // old hide deadline long past
        h.controller.handleTouch(.moved(Point(195, 250), time: h.clock.uptime, touchCount: 1))
        #expect(h.controller.metersVisible)
    }

    @Test func meterDurationIsConfigurable() {
        var s = PersistedState(); s.settings.meterHoldSeconds = 3
        let h = Harness(state: s)
        h.play(Trace.tap(start: 1_001))
        h.wait(2.5)
        #expect(h.controller.metersVisible)
        h.wait(0.7)
        #expect(!h.controller.metersVisible)
    }

    // G07
    @Test func singleTapRevealsMetersWithoutChangingOutput() {
        let h = Harness()
        let before = h.controller.output
        let writes = h.driver.writes.count
        h.play(Trace.tap(start: 1_001))
        #expect(h.controller.metersVisible)
        #expect(h.controller.output == before)
        #expect(h.driver.writes.count == writes)
    }

    @Test func doubleTapTogglesOffAndOnRetainingValues() {
        let h = Harness()
        let level = h.controller.level
        h.play(Trace.doubleTap(start: 1_001))
        #expect(!h.controller.isOn)
        #expect(h.controller.renderColor == .black)
        #expect(h.driver.brightness == 0)
        #expect(!h.controller.metersVisible)
        #expect(h.controller.level == level)
        h.play(Trace.doubleTap(start: 1_003))
        #expect(h.controller.isOn)
        #expect(h.controller.level == level)
        #expect(h.driver.brightness == h.controller.output.hardwareBrightness)
    }

    @Test func firstTapWhileOffShowsNothing() {
        let h = Harness()
        h.controller.setOn(false)
        h.controller.handleTouch(.began(Trace.center, time: 1_001, touchCount: 1, size: Trace.size))
        #expect(!h.controller.metersVisible)
        #expect(h.controller.renderColor == .black)
        h.controller.handleTouch(.ended(Trace.center, time: 1_001.08, remainingTouches: 0))
        #expect(!h.controller.metersVisible)
        #expect(h.controller.renderColor == .black)
    }

    @Test func dragWhileOffDoesNothing() {
        let h = Harness()
        h.controller.setOn(false)
        let level = h.controller.level
        h.play(Trace.drag(dx: 0, dy: -300, duration: 1, start: 1_001))
        #expect(h.controller.level == level && !h.controller.isOn)
    }

    // G08
    @Test func longPressOpensMenuWithoutChangingLight() {
        let h = Harness()
        let level = h.controller.level
        h.play(Trace.hold(start: 1_001, duration: 0.9))
        #expect(h.controller.isMenuOpen)
        #expect(h.controller.level == level && h.controller.isOn)
        #expect(!h.controller.metersVisible)
        h.controller.closeMenu()
        #expect(!h.controller.isMenuOpen)
    }

    @Test func touchesAreIgnoredWhileMenuOpen() {
        let h = Harness()
        h.controller.openMenu()
        let level = h.controller.level
        h.play(Trace.drag(dx: 0, dy: -300, duration: 1, start: 1_001))
        #expect(h.controller.level == level)
    }

    @Test func multitouchCancelKeepsLightStable() {
        let h = Harness()
        h.controller.handleTouch(.began(Trace.center, time: 1_001, touchCount: 1, size: Trace.size))
        h.controller.handleTouch(.moved(Point(195, 350), time: 1_001.1, touchCount: 1))
        let mid = h.controller.level
        h.controller.handleTouch(.began(Point(50, 50), time: 1_001.15, touchCount: 2, size: Trace.size))
        h.controller.handleTouch(.moved(Point(195, 100), time: 1_001.2, touchCount: 2))
        h.controller.handleTouch(.ended(Point(195, 100), time: 1_001.3, remainingTouches: 0))
        #expect(h.controller.level == mid)
        #expect(!h.controller.isMenuOpen && h.controller.isOn)
    }

    // G09
    @Test func lockBlocksSwipesAndDoubleTaps() {
        let h = Harness()
        h.controller.setLocked(true)
        let level = h.controller.level
        h.play(Trace.drag(dx: 0, dy: -300, duration: 1, start: 1_001))
        h.play(Trace.drag(dx: 0, dy: -160, duration: 0.1, start: 1_003))
        h.play(Trace.doubleTap(start: 1_005))
        #expect(h.controller.level == level && h.controller.isOn && h.controller.isLocked)
        #expect(h.controller.lockHintVisible)
        #expect(!h.controller.metersVisible)
    }

    @Test func ordinaryLongPressDoesNotUnlockButDeliberateOneDoes() {
        let h = Harness()
        h.controller.setLocked(true)
        h.play(Trace.hold(start: 1_001, duration: 0.7))
        #expect(h.controller.isLocked && !h.controller.isMenuOpen)
        h.play(Trace.hold(start: 1_003, duration: 1.2))
        #expect(!h.controller.isLocked)
        #expect(!h.controller.isMenuOpen)                 // unlock press does not also open menu
    }

    @Test func accessibleLockEquivalent() {
        let h = Harness()
        h.controller.toggleLock()
        #expect(h.controller.isLocked)
        h.controller.accessibilityAdjustIntensity(steps: 2)
        #expect(h.controller.level == .firstLaunch)
        h.controller.toggleLock()
        #expect(!h.controller.isLocked)
        h.controller.accessibilityAdjustIntensity(steps: 2)
        #expect(abs(h.controller.level.intensity - 0.30) < 1e-9)
    }

    @Test func accessibleColorStepsByLandmark() {
        let h = Harness()
        h.controller.accessibilityStepColor(direction: 1)
        #expect(h.controller.level.colorPosition == Spectrum.landmark(id: "candle")!.position)
        h.controller.accessibilityStepColor(direction: -1)
        h.controller.accessibilityStepColor(direction: -1)
        #expect(h.controller.level.colorPosition == Spectrum.landmark(id: "redOrange")!.position)
        #expect(h.controller.accessibilityValueDescription.contains("Red-orange"))
    }

    @Test func gesturesDoNotSaveEveryFrame() {
        let h = Harness()
        let before = h.store.saveCount
        h.play(Trace.drag(dx: 0, dy: -300, duration: 1, start: 1_001))
        #expect(h.store.saveCount == before)
        h.wait(0.6)
        #expect(h.store.saveCount == before + 1)
        #expect(h.store.state?.lastLevel == h.controller.level)
    }

    @Test func brightnessIsNotRewrittenWhenUnchanged() {
        let h = Harness()
        let n = h.driver.writes.count
        h.play(Trace.tap(start: 1_001))
        h.play(Trace.hold(start: 1_002, duration: 0.4))
        #expect(h.driver.writes.count == n)
    }

    @Test func detentHapticsInDiscreteMode() {
        var s = PersistedState(); s.settings.discreteColor = true
        s.lastLevel = LightLevel(intensity: 0.5, colorPosition: 0.30)
        let h = Harness(state: s)
        h.play(Trace.drag(dx: 120, dy: 0, duration: 2, start: 1_001))
        #expect(h.haptics.played.contains(.landmark))
    }

    @Test func hapticsCanBeDisabled() {
        var s = PersistedState(); s.settings.haptics = false
        let h = Harness(state: s)
        h.play(Trace.drag(dx: 0, dy: -160, duration: 0.1, start: 1_001))
        h.controller.toggleLock()
        #expect(h.haptics.played.isEmpty)
    }
}
