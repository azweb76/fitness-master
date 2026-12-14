import SwiftUI
import WatchKit

@main
struct FitnessMasterWatchApp: App {
    @StateObject private var model = WatchModel()
    @WKApplicationDelegateAdaptor private var delegate: WatchAppDelegate
    @ObservedObject private var relay = HeartRateRelaySession.shared

    var body: some Scene {
        WindowGroup {
            Group {
                if relay.isActive {
                    HeartRateRelayView(relay: relay)
                } else {
                    WatchHomeView()
                }
            }
            .environmentObject(model)
            .tint(.blue)
        }
    }
}
