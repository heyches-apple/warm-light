import ScreenLightCore
import SwiftUI
import UIKit

@main
struct ScreenLightApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            RootView(controller: AppModel.shared.controller,
                     tools: AppModel.shared.controller.tools,
                     services: AppModel.shared.services,
                     onWindowAvailable: { AppModel.shared.windowAvailable($0) })
                .onOpenURL { url in
                    if let command = LaunchCommand(url: url) { IntentRouter.shared.request(command) }
                }
        }
    }
}

/// Needed only to route Home Screen quick actions through a scene delegate.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem, let command = QuickActions.command(for: item) {
            IntentRouter.shared.request(command)
        }
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        guard let command = QuickActions.command(for: shortcutItem) else { completionHandler(false); return }
        IntentRouter.shared.request(command)
        completionHandler(true)
    }
}
