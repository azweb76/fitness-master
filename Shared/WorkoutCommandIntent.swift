import Foundation
#if canImport(ActivityKit)
import AppIntents

/// Buttons on the workout Live Activity (Lock Screen and Dynamic Island).
enum WorkoutCommand: String, Sendable {
    case skipRest, addRest, pause, resume

    static let notification = Notification.Name("ArizonaFitWorkoutCommand")
}

/// Runs in the app's process: the open workout screen listens for the notification and updates its engine.
/// Compiled into the app and the widget extension.
struct WorkoutCommandIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Control workout"
    static var isDiscoverable = false

    @Parameter(title: "Command")
    var command: String

    init() {}

    init(_ command: WorkoutCommand) {
        self.command = command.rawValue
    }

    func perform() async throws -> some IntentResult {
        let value = command
        await MainActor.run {
            NotificationCenter.default.post(name: WorkoutCommand.notification, object: nil, userInfo: ["command": value])
        }
        return .result()
    }
}
#endif
