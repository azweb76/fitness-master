import SwiftUI
import UserNotifications

@main
struct ArizonaFitApp: App {
    @StateObject private var appModel = AppModel()

    init() {
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
    }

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
