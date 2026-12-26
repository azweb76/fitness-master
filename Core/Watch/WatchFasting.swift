import Foundation

struct WatchFastingSnapshot: Codable, Hashable, Sendable {
    static let complicationKind = "ArizonaFitFasting"
    private static let snapshotKey = "watchFasting"

    let revision: Int
    let isEnabled: Bool
    let startedAt: Date?
    let goalDate: Date?
    let weeklyGoal: Int
    let completedThisWeek: Int
    let week: DateInterval?

    func completedCount(at date: Date) -> Int {
        guard let week, week.start <= date, date < week.end else { return 0 }
        return completedThisWeek
    }

    func activeProgress(at date: Date) -> Double? {
        guard let startedAt, let goalDate, goalDate > startedAt else { return nil }
        return min(1, max(0, date.timeIntervalSince(startedAt) / goalDate.timeIntervalSince(startedAt)))
    }

    var activeInterval: ClosedRange<Date>? {
        guard let startedAt, let goalDate, goalDate > startedAt else { return nil }
        return startedAt...goalDate
    }

    func complicationDates(startingAt now: Date) -> [Date] {
        guard isEnabled else { return [now] }
        var dates: Set<Date> = [now]
        if let interval = activeInterval {
            let duration = interval.upperBound.timeIntervalSince(interval.lowerBound)
            for step in 1...8 {
                let date = interval.lowerBound.addingTimeInterval(Double(step) * duration / 8)
                if date > now { dates.insert(date) }
            }
        }
        if let end = week?.end, end > now { dates.insert(end) }
        return dates.sorted()
    }

    func save(to defaults: UserDefaults?) {
        if let data = try? JSONEncoder().encode(self) {
            defaults?.set(data, forKey: Self.snapshotKey)
        }
    }

    static func load(from defaults: UserDefaults?) -> Self? {
        guard let data = defaults?.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}

struct WatchFastingCommand: Sendable {
    static let actionKey = "fastingAction"
    static let revisionKey = "fastingRevision"
    static let snapshotKey = "fastingSnapshot"
    static let acceptedKey = "fastingAccepted"

    enum Action: String, Sendable {
        case start, end, cancel
    }

    let action: Action
    let revision: Int

    init(action: Action, revision: Int) {
        self.action = action
        self.revision = revision
    }

    init?(message: [String: Any]) {
        guard let value = message[Self.actionKey] as? String,
              let action = Action(rawValue: value),
              let revision = message[Self.revisionKey] as? Int else { return nil }
        self.init(action: action, revision: revision)
    }

    var message: [String: Any] {
        [Self.actionKey: action.rawValue, Self.revisionKey: revision]
    }
}
