import ScreenLightCore
import UIKit

/// Composition root: builds the one LightController with live drivers and forwards scene
/// lifecycle notifications to it. Holds no light state of its own.
@MainActor
final class AppModel {
    static let shared = AppModel()

    let controller: LightController
    let services: ToolServices
    private let driver = UIKitDisplayDriver()
    private let scheduler = MainActorWakeScheduler()
    private var lifecycleStarted = false
    private var observers: [NSObjectProtocol] = []
    private weak var window: UIWindow?
    /// UIKit-level black cover committed synchronously on background, so the app-switcher
    /// snapshot can never show the lit screen even if SwiftUI has not redrawn yet.
    private var snapshotCover: UIView?

    /// UI tests launch with this argument to get a fresh, in-memory store.
    static let uiTestingArgument = "-ui-testing"

    private init() {
        let isUITesting = ProcessInfo.processInfo.arguments.contains(AppModel.uiTestingArgument)
        let store: StateStore = isUITesting ? InMemoryStateStore() : FileStateStore(url: FileStateStore.defaultURL())
        // Constructing these probes hardware only: no permission prompt, no session (A03).
        let media = MediaStore()
        let capture = CaptureService(media: media)
        controller = LightController(store: store, driver: driver, haptics: UIKitHaptics(),
                                     clock: SystemClock(), scheduler: scheduler,
                                     camera: capture, media: media, recognizer: Recognizer(media: media))
        services = ToolServices(capture: capture, media: media)
        capture.onEvent = { [weak controller] event in controller?.tools.handle(event) }
        scheduler.onWake = { [weak controller] in controller?.tick() }
        IntentRouter.shared.attach { [weak self] command in self?.perform(command) }
    }

    /// Called once the light surface is in a window and its screen is known. Lifecycle only
    /// starts here so the first brightness capture reads the real screen.
    func windowAvailable(_ window: UIWindow) {
        self.window = window
        guard let screen = window.windowScene?.screen else { return }
        driver.screen = screen
        guard !lifecycleStarted else { return }
        lifecycleStarted = true
        observe()
        refreshShortcutParameters()
        let state = UIApplication.shared.applicationState
        if state != .background { controller.sceneWillEnterForeground() }
        if state == .active { controller.sceneDidBecomeActive() }
    }

    private func observe() {
        let nc = NotificationCenter.default
        func on(_ name: Notification.Name, object: Any? = nil, _ action: @escaping @MainActor (LightController) -> Void) {
            observers.append(nc.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    action(self.controller)
                }
            })
        }
        on(UIScene.willEnterForegroundNotification) { [weak self] controller in
            controller.sceneWillEnterForeground()   // brightness acquired first…
            self?.removeSnapshotCover()             // …then the light is uncovered
        }
        on(UIScene.didActivateNotification) { $0.sceneDidBecomeActive() }
        on(UIScene.willDeactivateNotification) { $0.sceneWillResignActive() }
        on(UIScene.didEnterBackgroundNotification) { [weak self] controller in
            self?.installSnapshotCover()
            controller.sceneDidEnterBackground()
            QuickActions.update(favorites: controller.favorites)
            self?.refreshShortcutParameters()
        }
        on(UIApplication.willTerminateNotification) { $0.appWillTerminate() }
        on(UIScreen.brightnessDidChangeNotification) { $0.systemBrightnessChanged() }
        on(ProcessInfo.thermalStateDidChangeNotification) { $0.tools.handle(.thermalChanged(AppModel.thermalLevel())) }
        controller.tools.handle(.thermalChanged(AppModel.thermalLevel()))
    }

    private func installSnapshotCover() {
        guard let window, snapshotCover == nil else { return }
        let cover = UIView(frame: window.bounds)
        cover.backgroundColor = .black
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.isUserInteractionEnabled = false
        window.addSubview(cover)
        snapshotCover = cover
        CATransaction.flush()
    }

    private func removeSnapshotCover() {
        snapshotCover?.removeFromSuperview()
        snapshotCover = nil
    }

    /// Lets Siri/Shortcuts learn new or renamed favorites for the parameterized phrase.
    private func refreshShortcutParameters() {
        ScreenLightShortcuts.updateAppShortcutParameters()
    }

    static func thermalLevel() -> ThermalLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .serious
        }
    }

    /// Every external entry point opens the screen light (deliberate action; leaves any tool).
    func perform(_ command: LaunchCommand) {
        switch command {
        case .lastLight:
            controller.closeMenu()
            controller.returnToScreenLight()
            controller.setOn(true)
        case let .favorite(id):
            controller.closeMenu()
            controller.applyFavorite(id: id)
        }
    }
}
