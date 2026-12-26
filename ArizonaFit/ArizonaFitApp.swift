import SwiftUI
import UserNotifications

@main
struct ArizonaFitApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appModel = AppModel.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appModel)
                .environmentObject(appModel.training)
                .environmentObject(appModel.health)
                .environmentObject(appModel.cloud)
                .environmentObject(appModel.household)
                .environmentObject(appModel.insights)
        }
    }
}

private final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     willFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
        return true
    }
}
