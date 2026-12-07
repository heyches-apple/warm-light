import Foundation
@testable import ScreenLightCore

/// Controllable monotonic clock. `advance` moves both clocks; `sleepDevice` moves only the
/// continuous clock (device asleep: uptime pauses, continuous keeps counting).
final class FakeClock: MonotonicClock, @unchecked Sendable {
    var uptime: Double
    var continuous: Double
    init(uptime: Double = 1_000, continuous: Double = 50_000) {
        self.uptime = uptime
        self.continuous = continuous
    }
    func advance(_ s: Double) { uptime += s; continuous += s }
    func sleepDevice(_ s: Double) { continuous += s }
}

@MainActor
final class FakeDisplayDriver: DisplayDriver {
    var brightness: Double
    private(set) var writes: [Double] = []
    private(set) var idleTimerDisabled = false
    private(set) var idleTimerChanges: [Bool] = []
    init(brightness: Double = 0.5) { self.brightness = brightness }
    func setBrightness(_ value: Double) { brightness = value; writes.append(value) }
    func setIdleTimerDisabled(_ disabled: Bool) { idleTimerDisabled = disabled; idleTimerChanges.append(disabled) }
    /// Simulates the user or OS changing brightness outside the app.
    func externalChange(to value: Double) { brightness = value }
}

@MainActor
final class FakeScheduler: WakeScheduler {
    private(set) var requested: Double?
    private(set) var requestCount = 0
    func scheduleWake(atUptime deadline: Double?) { requested = deadline; requestCount += 1 }
}

@MainActor
final class FakeHaptics: HapticsDriver {
    private(set) var played: [HapticKind] = []
    func play(_ kind: HapticKind) { played.append(kind) }
}

/// A fully wired controller on fakes, already foreground-active (unless `activate: false`).
@MainActor
struct Harness {
    let clock = FakeClock()
    let driver: FakeDisplayDriver
    let store: InMemoryStateStore
    let scheduler = FakeScheduler()
    let haptics = FakeHaptics()
    let camera: FakeCameraDriver
    let media = FakeMediaDriver()
    let recognizer = FakeRecognizer()
    let controller: LightController

    var tools: ToolController { controller.tools }

    init(state: PersistedState? = nil, systemBrightness: Double = 0.5, activate: Bool = true,
         camera: FakeCameraDriver = FakeCameraDriver(), pendingMedia: [(UUID, MediaKind)] = []) {
        driver = FakeDisplayDriver(brightness: systemBrightness)
        store = InMemoryStateStore(state: state)
        self.camera = camera
        media.pending = pendingMedia
        controller = LightController(store: store, driver: driver, haptics: haptics, clock: clock, scheduler: scheduler,
                                     camera: camera, media: media, recognizer: recognizer)
        if activate {
            controller.sceneWillEnterForeground()
            controller.sceneDidBecomeActive()
        }
    }

    static let screen = Size(390, 844)   // iPhone 14 portrait points

    /// Feeds a trace, advancing the fake clock to each sample's timestamp and ticking as the
    /// host would at scheduled deadlines.
    func play(_ trace: [TouchInput]) {
        for input in trace {
            let t: Double
            switch input {
            case let .began(_, time, _, _), let .moved(_, time, _), let .ended(_, time, _): t = time
            case let .cancelled(time): t = time
            }
            advanceTicking(to: t)
            controller.handleTouch(input)
        }
    }

    /// Advances to `time`, firing `tick()` at every scheduled deadline on the way.
    func advanceTicking(to time: Double) {
        while let d = controller.nextDeadline, d <= time, d >= clock.uptime {
            clock.advance(d - clock.uptime)
            controller.tick()
            if controller.nextDeadline == d { break }
        }
        if time > clock.uptime { clock.advance(time - clock.uptime) }
    }

    func wait(_ seconds: Double) { advanceTicking(to: clock.uptime + seconds) }
}
