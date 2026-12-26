import Foundation
import Observation

@MainActor
@Observable
final class FastingStore {
    private static let key = "fasting.state"
    private let defaults: UserDefaults
    private static let revisionKey = "fasting.watchRevision"

    @ObservationIgnored private var reminderUpdate: Task<Void, Never>?
    @ObservationIgnored private var revision: Int
    @ObservationIgnored var onChange: () -> Void = {}

    var state: FastingState {
        didSet {
            guard state != oldValue else { return }
            revision += 1
            do {
                defaults.set(try JSONEncoder().encode(state), forKey: Self.key)
                defaults.set(revision, forKey: Self.revisionKey)
            } catch {
                DiagnosticLog.shared.record("fasting: couldn't save settings: \(error.localizedDescription)")
            }
            if state.startReminderDays != oldValue.startReminderDays ||
                (!state.startReminderDays.isEmpty && state.plannedStartMinute != oldValue.plannedStartMinute) ||
                state.goalReminderDate(after: .distantPast) != oldValue.goalReminderDate(after: .distantPast) {
                refreshReminders()
            }
            onChange()
        }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        self.revision = defaults.integer(forKey: Self.revisionKey)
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

    func watchSnapshot(at now: Date = Date(), calendar: Calendar = .current) -> WatchFastingSnapshot {
        WatchFastingSnapshot(revision: revision, isEnabled: state.isEnabled,
                             startedAt: state.active?.startedAt, goalDate: state.active?.goalDate,
                             weeklyGoal: state.weeklyGoal, completedThisWeek: state.completedThisWeek(at: now, calendar: calendar),
                             week: calendar.dateInterval(of: .weekOfYear, for: now))
    }

    /// A stale command cannot change the timer after another device already acted.
    func apply(_ command: WatchFastingCommand, at now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard state.isEnabled, command.revision == revision else { return false }
        switch command.action {
        case .start: state.start(at: now, calendar: calendar)
        case .end: state.end(at: now)
        case .cancel:
            if let active = state.active { state.cancel(active) }
        }
        return command.revision != revision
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
