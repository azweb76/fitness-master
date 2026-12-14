import SwiftUI

@main
struct FitnessMasterWatchApp: App {
    @StateObject private var model = WatchModel()

    var body: some Scene {
        WindowGroup {
            WatchHomeView()
                .environmentObject(model)
                .tint(.blue)
        }
    }
}
