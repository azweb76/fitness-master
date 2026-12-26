import SwiftUI
import WatchKit

@main
struct ArizonaFitWatchApp: App {
    @ObservedObject private var model = WatchModel.shared
    @WKApplicationDelegateAdaptor private var delegate: WatchAppDelegate
    @ObservedObject private var relay = HeartRateRelaySession.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if model.active == nil, relay.isActive || (model.phoneReachable && model.phoneWorkout != nil) {
                    HeartRateRelayView(relay: relay)
                } else {
                    WatchHomeView()
                }
            }
            .environmentObject(model)
            .tint(.blue)
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active {
                    model.requestMissingContext()
                    model.refreshPhoneWorkout()
                }
            }
        }
    }
}
