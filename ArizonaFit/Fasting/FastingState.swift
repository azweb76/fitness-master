import Foundation

struct FastingState: Codable, Equatable, Sendable {
    static let durationRange = 1...23

    struct ActiveFast: Codable, Equatable, Sendable {
        let startedAt: Date
        let goalHours: Int

        var goalDate: Date { startedAt.addingTimeInterval(Double(goalHours) * 3600) }

        func elapsed(at date: Date) -> TimeInterval { max(0, date.timeIntervalSince(startedAt)) }

        func progress(at date: Date) -> Double {
            min(1, elapsed(at: date) / (Double(goalHours) * 3600))
        }

        /// Times show in whole minutes, so a fast is past its goal from the first minute over.
        func isPastGoal(at date: Date) -> Bool { date.timeIntervalSince(goalDate) >= 60 }
    }

    struct LoggedFast: Codable, Equatable, Sendable {
        let fast: ActiveFast
        let endedAt: Date

        var metGoal: Bool { endedAt >= fast.goalDate }
    }

    enum ManualEntry {
        case start(Date)
        case end(ActiveFast, Date)
        case completed(start: Date, end: Date)
    }

    var isEnabled = false
    var goalHours = 12
    var weeklyGoal = 2
    var plannedWeekdays: Set<Int> = []
    var plannedStartMinute = 19 * 60
    var remindAtPlannedStart = false
    var remindAtGoal = false
    var reason: String?
    // Older schedules have no overrides and keep using their saved default.
    private(set) var weekdayDurations: [Int: Int]?
    private(set) var active: ActiveFast?
    private(set) var history: [LoggedFast] = []

    var startReminderDays: Set<Int> {
        isEnabled && remindAtPlannedStart ? plannedWeekdays : []
    }

    func goalReminderDate(after now: Date) -> Date? {
        guard isEnabled, remindAtGoal, let date = active?.goalDate, date > now else { return nil }
        return date
    }

    mutating func planToEnd(at wakeMinute: Int) {
        plannedStartMinute = (wakeMinute - goalHours * 60 + 24 * 60) % (24 * 60)
    }

    func duration(on weekday: Int) -> Int { weekdayDurations?[weekday] ?? goalHours }

    func plannedEndMinute(on weekday: Int) -> Int {
        (plannedStartMinute + duration(on: weekday) * 60) % (24 * 60)
    }

    mutating func setDuration(_ hours: Int?, on weekday: Int) {
        guard plannedWeekdays.contains(weekday) else { return }
        if let hours, !Self.durationRange.contains(hours) { return }
        var durations = weekdayDurations ?? [:]
        durations[weekday] = hours
        weekdayDurations = durations.isEmpty ? nil : durations
    }

    mutating func start(at date: Date, calendar: Calendar = .current) {
        guard isEnabled, active == nil else { return }
        active = fast(startingAt: date, calendar: calendar)
    }

    mutating func end(at date: Date) {
        guard let active, date >= active.startedAt else { return }
        history.append(LoggedFast(fast: active, endedAt: date))
        self.active = nil
    }

    mutating func cancel(_ expected: ActiveFast) {
        guard active == expected else { return }
        active = nil
    }

    func canLog(_ entry: ManualEntry, now: Date) -> Bool {
        guard isEnabled else { return false }
        switch entry {
        case .start(let start):
            return active == nil && start <= now && history.allSatisfy { $0.endedAt <= start }
        case .end(let expected, let end):
            return active == expected && expected.startedAt < end && end <= now
        case .completed(let start, let end):
            guard start < end, end <= now, active.map({ end <= $0.startedAt }) ?? true else { return false }
            return history.allSatisfy { $0.endedAt <= start || end <= $0.fast.startedAt }
        }
    }

    @discardableResult
    mutating func log(_ entry: ManualEntry, now: Date, calendar: Calendar = .current) -> Bool {
        guard canLog(entry, now: now) else { return false }
        switch entry {
        case .start(let start):
            self.start(at: start, calendar: calendar)
        case .end(_, let end):
            self.end(at: end)
        case .completed(let start, let end):
            history.append(LoggedFast(fast: fast(startingAt: start, calendar: calendar), endedAt: end))
            history.sort { $0.endedAt < $1.endedAt }
        }
        return true
    }

    private func fast(startingAt date: Date, calendar: Calendar) -> ActiveFast {
        let weekday = calendar.component(.weekday, from: date)
        let hours = plannedWeekdays.contains(weekday) ? duration(on: weekday) : goalHours
        return ActiveFast(startedAt: date, goalHours: hours)
    }

    func completedThisWeek(at date: Date, calendar: Calendar) -> Int {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: date) else { return 0 }
        return history.count { $0.metGoal && $0.endedAt >= week.start && $0.endedAt <= date }
    }
}
