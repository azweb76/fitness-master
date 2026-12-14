import Foundation
import WatchConnectivity

/// The watch side of the phone link: keeps the latest workouts offered by the phone
/// and sends finished workouts back (queued by the system until the phone is reachable).
@MainActor
final class WatchModel: NSObject, ObservableObject {
    @Published private(set) var context: WatchContext?
    @Published var active: WatchWorkoutOption?

    private static let contextKey = "watchContext"

    override init() {
        super.init()
        if let saved = UserDefaults.standard.data(forKey: Self.contextKey) {
            context = try? JSONFileStore<WatchContext>.decode(saved)
        }
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    /// Workouts to offer: the next plan session first, then quick workouts.
    var options: [WatchWorkoutOption] {
        guard let context else { return [] }
        return (context.next.map { [$0] } ?? []) + context.quick
    }

    var units: UnitSystem { context?.units ?? .imperial }

    func send(_ workout: CompletedWorkout) {
        guard WCSession.isSupported(), let message = try? WatchWorkoutTransfer.message(for: workout) else { return }
        WCSession.default.transferUserInfo(message)
    }

    fileprivate func receive(_ message: [String: Any]) {
        guard let context = WatchContext(message: message) else { return }
        self.context = context
        if let data = try? JSONFileStore<WatchContext>.encode(context) {
            UserDefaults.standard.set(data, forKey: Self.contextKey)
        }
    }
}

extension WatchModel: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let message = session.receivedApplicationContext
        Task { @MainActor in self.receive(message) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in self.receive(applicationContext) }
    }
}
