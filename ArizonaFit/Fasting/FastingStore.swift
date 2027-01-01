import Foundation
import Observation
import UIKit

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
            if Self.remindersChange(from: oldValue, to: state) {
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

    /// Whether the scheduled fasting reminders differ between two states. Starting, ending or cancelling a fast
    /// always counts, because start reminders are held back while a fast runs.
    nonisolated static func remindersChange(from old: FastingState, to new: FastingState) -> Bool {
        new.startReminderDays != old.startReminderDays ||
            (!new.startReminderDays.isEmpty && new.plannedStartMinute != old.plannedStartMinute) ||
            (new.active == nil) != (old.active == nil) ||
            new.goalReminderDate(after: .distantPast) != old.goalReminderDate(after: .distantPast)
    }

    func refreshReminders() {
        let previous = reminderUpdate
        previous?.cancel()
        // A fast started from the watch or Siri can wake the app in the background: finish the update before iOS
        // suspends it, so a start reminder never fires during that fast.
        let background = BackgroundTime(name: "Fasting reminders")
        reminderUpdate = Task { [weak self] in
            defer { background.end() }
            await previous?.value
            guard let self, !Task.isCancelled else { return }
            await ReminderScheduler.applyFasting(state)
        }
    }
}

/// Asks iOS for time to finish work after the app goes to the background. Ends once, when the work is done or the time runs out.
@MainActor
private final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
