import Foundation

public struct Point: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    func distance(to o: Point) -> Double { hypot(x - o.x, y - o.y) }
}

public struct Size: Equatable, Sendable {
    public var width: Double
    public var height: Double
    public init(_ width: Double, _ height: Double) { self.width = width; self.height = height }
}

public enum DragAxis: Equatable, Sendable { case vertical, horizontal, both }

/// Platform-neutral touch input. Timestamps are monotonic seconds (UITouch.timestamp base).
public enum TouchInput: Equatable, Sendable {
    case began(Point, time: Double, touchCount: Int, size: Size)
    case moved(Point, time: Double, touchCount: Int)
    case ended(Point, time: Double, remainingTouches: Int)
    case cancelled(time: Double)
}

/// Semantic gesture intents emitted by the engine.
public enum GestureEvent: Equatable, Sendable {
    /// First contact of a single finger.
    case touchBegan
    /// Relative adjustment. Up/right positive: dIntensity > 0 brighter, dColor > 0 whiter.
    case adjust(dIntensity: Double, dColor: Double, axis: DragAxis)
    /// Decisive flick: -1/0/+1 per axis toward the corresponding endpoint.
    case flick(intensity: Int, color: Int)
    case tap(count: Int)
    case longPress
    /// Touch sequence ended normally (after any tap/flick events).
    case touchEnded
    /// Touch sequence aborted (multitouch, system cancel, rotation, menu). No tap fires.
    case cancelled
}

/// Pure, deterministic gesture state machine: timestamped samples → intents (DECISIONS D-07).
/// Owns no timers; the host calls `tick(time:)` at `nextDeadline` to detect long presses.
public struct GestureEngine: Sendable {
    public var tuning: GestureTuning
    public var sensitivity: Double = 1
    public var momentum: Double = 0.6
    /// Set by the controller (longer while locked).
    public var longPressDuration: Double

    enum Phase: Equatable, Sendable {
        case idle
        /// Finger down, still inside the dead zone.
        case pressing(start: Point, startTime: Double)
        case dragging(axis: DragAxis, crossing: Point)
        /// Long press fired; remaining input in this sequence is ignored.
        case consumed
        /// Multitouch or cancellation; ignore until all fingers lift.
        case blocked
    }

    private(set) var phase: Phase = .idle
    private var size = Size(1, 1)
    private var lastPoint = Point(0, 0)
    private var velocity = VelocityTracker()
    private var lastTap: (time: Double, point: Point)?
    private var secondTapCandidate = false
    /// Where the most recent tap was released (view points). Used for tap-to-focus.
    public private(set) var lastTapPoint: Point?

    public init(tuning: GestureTuning = .standard) {
        self.tuning = tuning
        self.longPressDuration = tuning.longPressDuration
    }

    public var isTracking: Bool {
        switch phase { case .idle: return false; default: return true }
    }

    /// When the host must call `tick` (long-press detection), or nil.
    public var nextDeadline: Double? {
        if case let .pressing(_, startTime) = phase { return startTime + longPressDuration }
        return nil
    }

    public mutating func handle(_ input: TouchInput) -> [GestureEvent] {
        switch input {
        case let .began(p, time, count, size): return began(p, time: time, count: count, size: size)
        case let .moved(p, time, count): return moved(p, time: time, count: count)
        case let .ended(p, time, remaining): return ended(p, time: time, remaining: remaining)
        case .cancelled: return cancel()
        }
    }

    // MARK: - Transitions

    private mutating func began(_ p: Point, time: Double, count: Int, size: Size) -> [GestureEvent] {
        if count > 1 { return block() }
        switch phase {
        case .idle: break
        case .blocked: return []
        default: return block()     // a new primary touch while tracking = multitouch
        }
        self.size = Size(max(size.width, 1), max(size.height, 1))
        phase = .pressing(start: p, startTime: time)
        lastPoint = p
        velocity.reset()
        velocity.add(p, time: time)
        if let lastTap, time - lastTap.time <= tuning.doubleTapInterval,
           p.distance(to: lastTap.point) <= tuning.doubleTapMaxDistance {
            secondTapCandidate = true
        } else {
            secondTapCandidate = false
            lastTap = nil
        }
        return [.touchBegan]
    }

    private mutating func moved(_ p: Point, time: Double, count: Int) -> [GestureEvent] {
        if count > 1 { return phase == .blocked || phase == .idle ? [] : block() }
        var events = tick(time: time)
        switch phase {
        case let .pressing(start, _):
            velocity.add(p, time: time)
            let dx = p.x - start.x, dy = p.y - start.y
            guard hypot(dx, dy) > tuning.deadZone else { lastPoint = p; return events }
            let axis: DragAxis
            if abs(dx) >= tuning.axisDominance * abs(dy) { axis = .horizontal }
            else if abs(dy) >= tuning.axisDominance * abs(dx) { axis = .vertical }
            else { axis = .both }
            // Begin applying from the crossing point: travel inside the dead zone is discarded
            // so there is no jump at contact.
            phase = .dragging(axis: axis, crossing: p)
            lastPoint = p
            lastTap = nil
            secondTapCandidate = false
        case let .dragging(axis, _):
            velocity.add(p, time: time)
            let dx = p.x - lastPoint.x, dy = p.y - lastPoint.y
            lastPoint = p
            let v = velocity.velocity(window: tuning.velocityWindow)
            let dColor = axis == .vertical ? 0 : dx / size.width * gain(speed: abs(v.x))
            let dIntensity = axis == .horizontal ? 0 : -dy / size.height * gain(speed: abs(v.y))
            if dColor != 0 || dIntensity != 0 {
                events.append(.adjust(dIntensity: dIntensity, dColor: dColor, axis: axis))
            }
        case .idle, .consumed, .blocked:
            break
        }
        return events
    }

    private mutating func ended(_ p: Point, time: Double, remaining: Int) -> [GestureEvent] {
        if remaining > 0 {
            return phase == .blocked || phase == .idle ? [] : block()
        }
        var events = tick(time: time)
        switch phase {
        case .pressing:
            lastTapPoint = p
            if secondTapCandidate {
                events.append(.tap(count: 2))
                lastTap = nil
            } else {
                events.append(.tap(count: 1))
                lastTap = (time, p)
            }
            secondTapCandidate = false
            events.append(.touchEnded)
        case let .dragging(axis, crossing):
            let lastMoveTime = velocity.lastTime ?? time
            // A final position different from the last move is applied before evaluating flick.
            if p != lastPoint {
                events += moved(p, time: time, count: 1).filter { if case .adjust = $0 { return true }; return false }
            }
            let restedBeforeLift = p == lastPoint && time - lastMoveTime > tuning.releaseStaleness
            if !restedBeforeLift, let flick = flick(axis: axis, crossing: crossing, end: p) { events.append(flick) }
            events.append(.touchEnded)
        case .consumed:
            events.append(.touchEnded)
        case .blocked, .idle:
            break
        }
        phase = .idle
        return events
    }

    /// Host-driven deadline check. Fires a long press when a press is held in the dead zone.
    public mutating func tick(time: Double) -> [GestureEvent] {
        if case let .pressing(_, startTime) = phase, time - startTime >= longPressDuration - 1e-9 {
            phase = .consumed
            lastTap = nil
            secondTapCandidate = false
            return [.longPress]
        }
        return []
    }

    /// Cancels the current sequence (rotation, menu opened, system cancel).
    public mutating func cancel() -> [GestureEvent] {
        let wasActive = phase != .idle && phase != .blocked
        phase = .idle
        lastTap = nil
        secondTapCandidate = false
        return wasActive ? [.cancelled] : []
    }

    private mutating func block() -> [GestureEvent] {
        let wasActive = phase != .idle && phase != .blocked
        phase = .blocked
        lastTap = nil
        secondTapCandidate = false
        return wasActive ? [.cancelled] : []
    }

    // MARK: - Dynamics

    /// Slow movement uses base gain; faster movement ramps (smoothstep) to a bounded multiple.
    func gain(speed: Double) -> Double {
        let base = tuning.baseGain * sensitivity
        let span = max(tuning.accelerationHighSpeed - tuning.accelerationLowSpeed, 1e-6)
        let t = ((speed - tuning.accelerationLowSpeed) / span).unitClamped
        let smooth = t * t * (3 - 2 * t)
        return base * (1 + momentum.unitClamped * (tuning.maxAcceleration - 1) * smooth)
    }

    private func flick(axis: DragAxis, crossing: Point, end: Point) -> GestureEvent? {
        guard momentum > 0 else { return nil }
        let v = velocity.velocity(window: tuning.velocityWindow)
        let vx = v.x, vy = v.y
        let travelX = end.x - crossing.x
        let travelY = end.y - crossing.y
        func direction(speed: Double, travel: Double) -> Int {
            guard abs(speed) >= tuning.flickSpeed, abs(travel) >= tuning.flickMinTravel,
                  speed.sign == travel.sign else { return 0 }
            return speed > 0 ? 1 : -1
        }
        let colorDir = axis == .vertical ? 0 : direction(speed: vx, travel: travelX)
        let intensityDir = axis == .horizontal ? 0 : -direction(speed: vy, travel: travelY)
        return (colorDir != 0 || intensityDir != 0) ? .flick(intensity: intensityDir, color: colorDir) : nil
    }
}

/// Windowed velocity estimate (points/second) robust to 60/120 Hz sampling.
struct VelocityTracker: Sendable {
    private var samples: [(p: Point, t: Double)] = []

    mutating func reset() { samples.removeAll(keepingCapacity: true) }

    mutating func add(_ p: Point, time: Double) {
        if let last = samples.last, time < last.t { return }   // ignore non-monotonic samples
        samples.append((p, time))
        if samples.count > 32 { samples.removeFirst(samples.count - 32) }
    }

    var lastTime: Double? { samples.last?.t }

    /// Displacement over the most recent `window` seconds divided by elapsed time.
    func velocity(window: Double) -> (x: Double, y: Double) {
        guard let newest = samples.last else { return (0, 0) }
        let oldest = samples.last(where: { newest.t - $0.t >= window }) ?? samples.first!
        let dt = newest.t - oldest.t
        guard dt > 1e-4 else { return (0, 0) }
        return ((newest.p.x - oldest.p.x) / dt, (newest.p.y - oldest.p.y) / dt)
    }
}
