import Testing
@testable import ScreenLightCore

/// Engine-level tests on synthetic traces (G02–G05, G07, G08).
@Suite("Gesture engine")
struct GestureEngineTests {
    func run(_ trace: [TouchInput], engine: inout GestureEngine) -> [GestureEvent] {
        var out: [GestureEvent] = []
        for input in trace {
            if case let .moved(_, t, _) = input { out += engine.tick(time: t) }
            out += engine.handle(input)
        }
        return out
    }

    func run(_ trace: [TouchInput]) -> [GestureEvent] {
        var e = GestureEngine()
        return run(trace, engine: &e)
    }

    func totals(_ events: [GestureEvent]) -> (i: Double, c: Double) {
        events.reduce(into: (0.0, 0.0)) { acc, e in
            if case let .adjust(di, dc, _) = e { acc.0 += di; acc.1 += dc }
        }
    }

    func flicks(_ events: [GestureEvent]) -> [GestureEvent] {
        events.filter { if case .flick = $0 { return true }; return false }
    }

    // G02
    @Test func slowUpwardDragBrightensOnlyAndDownDims() {
        let up = totals(run(Trace.drag(dx: 0, dy: -200, duration: 2)))
        #expect(up.i > 0 && up.c == 0)
        let down = totals(run(Trace.drag(dx: 0, dy: 200, duration: 2)))
        #expect(down.i < 0 && down.c == 0)
    }

    @Test func slowHorizontalDragChangesColorOnlyRightIsWhiter() {
        let right = totals(run(Trace.drag(dx: 150, dy: 0, duration: 2)))
        #expect(right.c > 0 && right.i == 0)
        let left = totals(run(Trace.drag(dx: -150, dy: 0, duration: 2)))
        #expect(left.c < 0 && left.i == 0)
    }

    @Test func noJumpAtContact() {
        // The first adjust after crossing the dead zone is a single small frame delta.
        let events = run(Trace.drag(dx: 0, dy: -100, duration: 1))
        guard case let .adjust(di, _, _)? = events.first(where: { if case .adjust = $0 { return true }; return false }) else {
            Issue.record("no adjust"); return
        }
        #expect(di < 0.01)
    }

    @Test func slowDragMagnitudeIsProportionalToScreenFraction() {
        // A slow drag of a quarter screen height (minus dead zone) covers roughly a quarter range.
        let t = totals(run(Trace.drag(dx: 0, dy: -211, duration: 3)))
        #expect(t.i > 0.2 && t.i < 0.3)
    }

    // G03
    @Test func fastDragTravelsFartherThanSlowOverEqualDistance() {
        let slow = totals(run(Trace.drag(dx: 0, dy: -150, duration: 2.0)))
        let fast = totals(run(Trace.drag(dx: 0, dy: -150, duration: 0.15, holdBeforeLift: 0.2)))
        #expect(fast.i > slow.i * 1.5)
    }

    @Test(arguments: [(0.0, -160.0, 1, 0), (0.0, 160.0, -1, 0), (120.0, 0.0, 0, 1), (-120.0, 0.0, 0, -1)])
    func flickReachesEndpointDirection(dx: Double, dy: Double, intensity: Int, color: Int) {
        let events = run(Trace.drag(dx: dx, dy: dy, duration: 0.1))
        #expect(flicks(events) == [.flick(intensity: intensity, color: color)])
    }

    @Test func pausingBeforeLiftIsNotAFlick() {
        let events = run(Trace.drag(dx: 0, dy: -160, duration: 0.1, holdBeforeLift: 0.3))
        #expect(flicks(events).isEmpty)
    }

    @Test func slowDragIsNotAFlick() {
        #expect(flicks(run(Trace.drag(dx: 0, dy: -300, duration: 2))).isEmpty)
    }

    @Test func zeroMomentumDisablesAccelerationAndFlick() {
        var e = GestureEngine(); e.momentum = 0
        let fast = run(Trace.drag(dx: 0, dy: -150, duration: 0.1), engine: &e)
        var e2 = GestureEngine(); e2.momentum = 0
        let slow = run(Trace.drag(dx: 0, dy: -150, duration: 2), engine: &e2)
        #expect(flicks(fast).isEmpty)
        #expect(abs(totals(fast).i - totals(slow).i) < 0.01)
    }

    @Test(arguments: [60.0, 120.0])
    func refreshRateDoesNotChangeSlowDragResult(hz: Double) {
        let t = totals(run(Trace.drag(dx: 0, dy: -200, duration: 2, hz: hz)))
        let ref = totals(run(Trace.drag(dx: 0, dy: -200, duration: 2, hz: 120)))
        #expect(abs(t.i - ref.i) < 0.01)
    }

    // G05
    @Test func noisyVerticalDragStaysVertical() {
        let events = run(Trace.drag(dx: 15, dy: -250, duration: 1.5, noise: Trace.jitter(amplitude: 3)))
        #expect(totals(events).c == 0)
        #expect(totals(events).i > 0)
    }

    @Test func intentionalDiagonalAdjustsBoth() {
        let t = totals(run(Trace.drag(dx: 120, dy: -120, duration: 1.5)))
        #expect(t.i > 0 && t.c > 0)
    }

    @Test func smallJitterChangesNeither() {
        let events = run(Trace.drag(dx: 2, dy: -3, duration: 0.25, noise: Trace.jitter(amplitude: 2)))
        #expect(totals(events).i == 0 && totals(events).c == 0)
    }

    // G07
    @Test func singleAndDoubleTap() {
        #expect(run(Trace.tap()).contains(.tap(count: 1)))
        let dbl = run(Trace.doubleTap())
        #expect(dbl.filter { $0 == .tap(count: 2) }.count == 1)
        #expect(dbl.filter { $0 == .tap(count: 1) }.count == 1)
    }

    @Test func slowSecondTapIsTwoSingleTaps() {
        let events = run(Trace.doubleTap(gap: 0.5))
        #expect(!events.contains(.tap(count: 2)))
        #expect(events.filter { $0 == .tap(count: 1) }.count == 2)
    }

    @Test func distantSecondTapIsNotDoubleTap() {
        let events = run(Trace.tap() + Trace.tap(at: Point(20, 40), start: 1_000.2))
        #expect(!events.contains(.tap(count: 2)))
    }

    @Test func tripleTapIsOneDoubleThenSingle() {
        let events = run(Trace.doubleTap() + Trace.tap(start: 1_000.45))
        #expect(events.filter { $0 == .tap(count: 2) }.count == 1)
    }

    @Test func dragDoesNotProduceTap() {
        let events = run(Trace.drag(dx: 0, dy: -100, duration: 0.5))
        #expect(!events.contains { if case .tap = $0 { return true }; return false })
    }

    // G08
    @Test func longPressFiresOnceAndConsumesTap() {
        let events = run(Trace.hold(duration: 1.0))
        #expect(events.filter { $0 == .longPress }.count == 1)
        #expect(!events.contains { if case .tap = $0 { return true }; return false })
        #expect(!events.contains { if case .adjust = $0 { return true }; return false })
    }

    @Test func longPressDetectedByTickWithoutMovement() {
        var e = GestureEngine()
        _ = e.handle(.began(Trace.center, time: 10, touchCount: 1, size: Trace.size))
        #expect(e.nextDeadline == 10.6)
        #expect(e.tick(time: 10.59).isEmpty)
        #expect(e.tick(time: 10.6) == [.longPress])
        #expect(e.handle(.ended(Trace.center, time: 11, remainingTouches: 0)) == [.touchEnded])
    }

    @Test func movementAfterLongPressIsIgnored() {
        var e = GestureEngine()
        _ = e.handle(.began(Trace.center, time: 10, touchCount: 1, size: Trace.size))
        _ = e.tick(time: 10.7)
        let ev = e.handle(.moved(Point(195, 100), time: 10.8, touchCount: 1))
        #expect(ev.isEmpty)
    }

    @Test func secondFingerCancelsAndBlocksUntilAllLift() {
        var e = GestureEngine()
        _ = e.handle(.began(Trace.center, time: 10, touchCount: 1, size: Trace.size))
        _ = e.handle(.moved(Point(195, 380), time: 10.1, touchCount: 1))
        #expect(e.handle(.began(Point(100, 100), time: 10.15, touchCount: 2, size: Trace.size)) == [.cancelled])
        #expect(e.handle(.moved(Point(195, 300), time: 10.2, touchCount: 2)).isEmpty)
        #expect(e.handle(.ended(Point(100, 100), time: 10.25, remainingTouches: 1)).isEmpty)
        #expect(e.handle(.moved(Point(195, 200), time: 10.3, touchCount: 1)).isEmpty)
        #expect(e.handle(.ended(Point(195, 200), time: 10.35, remainingTouches: 0)).isEmpty)
        // Fully reset afterwards.
        #expect(e.handle(.began(Trace.center, time: 11, touchCount: 1, size: Trace.size)) == [.touchBegan])
    }

    @Test func cancelMidDragEmitsCancelledAndNoTap() {
        var e = GestureEngine()
        let trace = Array(Trace.drag(dx: 0, dy: -100, duration: 0.5).dropLast()) + [.cancelled(time: 1_000.6)]
        let events = run(trace, engine: &e)
        #expect(events.last == .cancelled)
        #expect(!e.isTracking)
    }

    @Test func orientationChangeNormalisesByCurrentDimensions() {
        // Landscape: same physical fraction of the (now shorter) height gives the same change.
        let landscape = Size(844, 390)
        let p = totals(run(Trace.drag(dx: 0, dy: -211, duration: 3)))
        let l = totals(run(Trace.drag(from: Point(422, 300), dx: 0, dy: -97.5, duration: 3, size: landscape)))
        #expect(abs(p.i - l.i) < 0.03)
    }

    @Test func nonMonotonicTimestampsAreIgnoredSafely() {
        var e = GestureEngine()
        _ = e.handle(.began(Trace.center, time: 10, touchCount: 1, size: Trace.size))
        _ = e.handle(.moved(Point(195, 380), time: 10.1, touchCount: 1))
        let ev = e.handle(.moved(Point(195, 370), time: 10.05, touchCount: 1))
        for case let .adjust(di, dc, _) in ev { #expect(di.isFinite && dc.isFinite) }
    }
}
