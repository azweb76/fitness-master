import SwiftUI

@main
struct ArizonaFitApp: App {
    @StateObject private var appModel = AppModel()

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
