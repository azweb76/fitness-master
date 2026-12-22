import Foundation
import Observation

@MainActor
@Observable
final class FastingStore {
    private static let key = "fasting.state"
    private let defaults: UserDefaults

    @ObservationIgnored private var reminderUpdate: Task<Void, Never>?

    var state: FastingState {
        didSet {
            guard state != oldValue else { return }
            do {
                defaults.set(try JSONEncoder().encode(state), forKey: Self.key)
            } catch {
                DiagnosticLog.shared.record("fasting: couldn't save settings: \(error.localizedDescription)")
            }
            if state.startReminderDays != oldValue.startReminderDays ||
                (!state.startReminderDays.isEmpty && state.plannedStartMinute != oldValue.plannedStartMinute) ||
                state.goalReminderDate(after: .distantPast) != oldValue.goalReminderDate(after: .distantPast) {
                refreshReminders()
            }
        }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key) {
            do {
                state = try JSONDecoder().decode(FastingState.self, from: data)
            } catch {
                DiagnosticLog.shared.record("fasting: couldn't read saved settings: \(error.localizedDescription)")
                state = FastingState()
            }
        } else {
            state = FastingState()
        }
    }

    func refreshReminders() {
        let previous = reminderUpdate
        previous?.cancel()
        reminderUpdate = Task { [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled else { return }
            await ReminderScheduler.applyFasting(state)
        }
    }
}
