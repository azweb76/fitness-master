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
    }

    struct LoggedFast: Codable, Equatable, Sendable {
        let fast: ActiveFast
        let endedAt: Date

        var metGoal: Bool { endedAt >= fast.goalDate }
    }

    var isEnabled = false
    var goalHours = 12
    var weeklyGoal = 2
    var plannedWeekdays: Set<Int> = []
    var plannedStartMinute = 19 * 60
    var remindAtPlannedStart = false
    var remindAtGoal = false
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
        let weekday = calendar.component(.weekday, from: date)
        let hours = plannedWeekdays.contains(weekday) ? duration(on: weekday) : goalHours
        active = ActiveFast(startedAt: date, goalHours: hours)
    }

    mutating func end(at date: Date) {
        guard let active, date >= active.startedAt else { return }
        history.append(LoggedFast(fast: active, endedAt: date))
        self.active = nil
    }

    func completedThisWeek(at date: Date, calendar: Calendar) -> Int {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: date) else { return 0 }
        return history.count { $0.metGoal && $0.endedAt >= week.start && $0.endedAt <= date }
    }
}
