import Foundation

/// A date on the training calendar stays on that local day when the device travels.
struct TrainingDay: Codable, Hashable, Comparable, Sendable {
    let year: Int
    let month: Int
    let day: Int

    init(_ date: Date, calendar: Calendar) {
        let parts = Self.civilCalendar(calendar).dateComponents([.year, .month, .day], from: date)
        year = parts.year ?? 1
        month = parts.month ?? 1
        day = parts.day ?? 1
    }

    func date(in calendar: Calendar) -> Date {
        Self.civilCalendar(calendar).date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
    }

    func adding(_ days: Int, calendar: Calendar) -> Self {
        let calendar = Self.civilCalendar(calendar)
        return Self(calendar.date(byAdding: .day, value: days, to: date(in: calendar)) ?? date(in: calendar),
                    calendar: calendar)
    }

    func days(since start: Self, calendar: Calendar) -> Int {
        let calendar = Self.civilCalendar(calendar)
        return calendar.dateComponents([.day], from: start.date(in: calendar), to: date(in: calendar)).day ?? 0
    }

    func weekday(in calendar: Calendar) -> Int {
        Self.civilCalendar(calendar).component(.weekday, from: date(in: calendar))
    }

    static func week(containing date: Date, calendar: Calendar) -> [Self] {
        let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date
        let first = Self(start, calendar: calendar)
        return (0..<7).map { first.adding($0, calendar: calendar) }
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    private static func civilCalendar(_ source: Calendar) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = source.timeZone
        return calendar
    }
}

struct ImportedSessionCredit: Codable, Hashable, Sendable {
    let sessionID: UUID
    let completedAt: Date

    static func preferred(_ lhs: Self, _ rhs: Self) -> Self {
        if lhs.completedAt != rhs.completedAt { return lhs.completedAt < rhs.completedAt ? lhs : rhs }
        return lhs.sessionID.uuidString < rhs.sessionID.uuidString ? lhs : rhs
    }

    static func matches(_ workout: ExternalWorkout, kind: SessionKind) -> Bool {
        switch kind {
        case .strengthA, .strengthB: ["figure.strengthtraining.traditional", "figure.strengthtraining.functional"].contains(workout.symbol)
        case .cardio, .zoneTwo: workout.isRun || ["figure.walk", "figure.run", "figure.outdoor.cycle"].contains(workout.symbol)
        case .easy: ["figure.walk", "figure.cooldown", "figure.flexibility"].contains(workout.symbol)
        case .hiit: workout.symbol == "figure.highintensity.intervaltraining"
        case .benchmark: false
        }
    }
}

struct TrainingSchedule: Codable, Hashable, Sendable {
    struct Entry: Codable, Hashable, Identifiable, Sendable {
        let id: UUID
        let kind: SessionKind
        var day: TrainingDay
        var missedDays: Set<TrainingDay> = []
        var workoutTitle: String?
        var rotationDay: TrainingDay?
        var planID: UUID?

        func displayTitle(lowImpact: Bool) -> String {
            workoutTitle ?? kind.suggestedTitle(lowImpact: lowImpact)
        }
    }

    struct Pause: Codable, Hashable, Sendable {
        let start: TrainingDay
        let end: TrainingDay

        func includes(_ day: TrainingDay) -> Bool { start <= day && day <= end }
    }

    enum Status: Hashable { case planned, complete, completedLate, missed, rest, paused, planEnded }

    struct Move: Hashable {
        let entry: Entry
        let day: TrainingDay
    }

    var programID: UUID
    var weekdays: Set<Int>
    var entries: [Entry] = []
    var pauses: [Pause] = []
    var endDay: TrainingDay?
    var updatedAt: Date
    var revision = UUID()

    static func merge(_ lhs: Self, _ rhs: Self, programID: UUID?) -> Self {
        let takeRight: Bool
        if lhs.programID != rhs.programID && (lhs.programID == programID || rhs.programID == programID) {
            takeRight = rhs.programID == programID
        } else if lhs.updatedAt != rhs.updatedAt {
            takeRight = rhs.updatedAt > lhs.updatedAt
        } else {
            takeRight = rhs.revision.uuidString > lhs.revision.uuidString
        }
        var winner = takeRight ? rhs : lhs
        let other = takeRight ? lhs : rhs
        let misses = Dictionary(other.entries.map { ($0.id, $0.missedDays) }, uniquingKeysWith: { $0.union($1) })
        for index in winner.entries.indices {
            let entry = winner.entries[index]
            winner.entries[index].missedDays.formUnion(misses[entry.id] ?? [])
        }
        return winner
    }

    static func defaultWeekdays(frequency: Int) -> Set<Int> {
        switch frequency {
        case ...3: [2, 4, 6]
        case 4: [2, 4, 6, 7]
        case 5: [2, 3, 4, 6, 7]
        default: [2, 3, 4, 5, 6, 7]
        }
    }

    func isPaused(_ day: TrainingDay) -> Bool { pauses.contains { $0.includes(day) } }

    func status(onEmptyDay day: TrainingDay) -> Status {
        if !allows(day) { return .planEnded }
        return isPaused(day) ? .paused : .rest
    }

    func status(of entry: Entry, today: TrainingDay, log: TrainingLog, calendar: Calendar) -> Status {
        let complete = log.programStatus(for: entry.id).isComplete
        guard entry.day < today else { return complete ? .complete : .planned }
        guard complete else { return .missed }
        let deadline = entry.day.adding(1, calendar: calendar).date(in: calendar)
        return log.completedSessionIDs(before: deadline).contains(entry.id) ? .complete : .completedLate
    }

    /// The future portion can be rebuilt without changing completed entries or erasing misses.
    mutating func arrange(program: Program, from today: TrainingDay, completed: Set<UUID>, calendar: Calendar) {
        if programID != program.id {
            entries = entries.compactMap { entry in
                guard entry.day >= today, !completed.contains(entry.id) else { return entry }
                return entry.archivedMiss()
            }
            programID = program.id
        }
        let available = program.weeks.flatMap(\.sessions)
        let currentIDs = Set(available.map(\.id))
        var occupied = Set(entries.filter {
            !currentIDs.contains($0.id) || $0.day < today || completed.contains($0.id)
        }.map(\.day))
        var day = today
        for session in available where !completed.contains(session.id) {
            let index = entries.firstIndex { $0.id == session.id }
            if let index, entries[index].day < today { continue }
            guard let next = nextFree(from: day, occupied: occupied, calendar: calendar) else {
                if let index, let archived = entries[index].archivedMiss() {
                    entries[index] = archived
                } else if let index {
                    entries.remove(at: index)
                }
                continue
            }
            day = next
            if let index {
                entries[index].day = day
            } else {
                entries.append(Entry(id: session.id, kind: session.kind, day: day))
            }
            occupied.insert(day)
        }
    }

    func move(id: UUID, to day: TrainingDay, today: TrainingDay, completed: Set<UUID>,
              allowSwap: Bool, activeIDs: Set<UUID>) -> Self? {
        guard activeIDs.contains(id), !completed.contains(id), day >= today, allows(day), !isPaused(day),
              let index = entries.firstIndex(where: { $0.id == id }), entries[index].day != day else { return nil }
        var proposal = self
        let originalDay = entries[index].day
        if let other = entries.firstIndex(where: { $0.day == day && $0.planID == entries[index].planID }) {
            let otherID = entries[other].id
            guard allowSwap, originalDay >= today, !isPaused(originalDay),
                  activeIDs.contains(otherID), !completed.contains(otherID) else { return nil }
            proposal.entries[other].day = originalDay
        }
        if originalDay < today { proposal.entries[index].missedDays.insert(originalDay) }
        proposal.entries[index].day = day
        return proposal
    }

    func suggestedMove(today: TrainingDay, completed: Set<UUID>, activeIDs: Set<UUID>, calendar: Calendar) -> Move? {
        guard let missed = entries.filter({
            $0.day < today && activeIDs.contains($0.id) && !completed.contains($0.id) && $0.kind != .benchmark
        }).min(by: { $0.day < $1.day }) else { return nil }
        let occupied = Dictionary(grouping: entries, by: \.day)
        for offset in 0..<14 {
            let day = today.adding(offset, calendar: calendar)
            guard allows(day), weekdays.contains(day.weekday(in: calendar)), !isPaused(day), occupied[day] == nil else { continue }
            guard let week = calendar.dateInterval(of: .weekOfYear, for: day.date(in: calendar)) else { continue }
            let weekStart = TrainingDay(week.start, calendar: calendar)
            let weekEnd = TrainingDay(week.end, calendar: calendar)
            let trainingDays = Set(entries.filter {
                $0.day >= weekStart && $0.day < weekEnd && ($0.day >= today || completed.contains($0.id))
            }.map(\.day))
            guard trainingDays.count < weekdays.count else { continue }
            let neighbors = [day.adding(-1, calendar: calendar), day.adding(1, calendar: calendar)]
            if missed.kind != .easy && neighbors.contains(where: { neighbor in
                occupied[neighbor]?.contains(where: { $0.kind != .easy && (neighbor >= today || completed.contains($0.id)) }) == true
            }) { continue }
            return Move(entry: missed, day: day)
        }
        return nil
    }

    func pausing(_ pause: Pause, today: TrainingDay, completed: Set<UUID>, activeIDs: Set<UUID>,
                 calendar: Calendar, preservesWeekdayRotation: Bool = false) -> Self? {
        guard pause.start >= today, pause.end >= pause.start,
              pause.end <= today.adding(366, calendar: calendar) else { return nil }
        var proposal = self
        proposal.pauses.append(pause)
        if preservesWeekdayRotation { return proposal }
        let affected = entries.indices.filter {
            let entry = entries[$0]
            return entry.day >= pause.start && activeIDs.contains(entry.id) && !completed.contains(entry.id)
        }.sorted { entries[$0].day < entries[$1].day }
        let affectedIDs = Set(affected.map { entries[$0].id })
        var occupied = Set(entries.filter { !affectedIDs.contains($0.id) }.map(\.day))
        var removed = Set<UUID>()
        for index in affected {
            guard let day = proposal.nextFree(from: max(entries[index].day, pause.end.adding(1, calendar: calendar)),
                                              occupied: occupied, calendar: calendar) else {
                removed.insert(entries[index].id)
                continue
            }
            proposal.entries[index].day = day
            occupied.insert(day)
        }
        proposal.entries = proposal.entries.compactMap { removed.contains($0.id) ? $0.archivedMiss() : $0 }
        return proposal
    }

    func allows(_ day: TrainingDay) -> Bool { endDay.map { day <= $0 } ?? true }

    private func nextFree(from start: TrainingDay, occupied: Set<TrainingDay>, calendar: Calendar) -> TrainingDay? {
        let preferred = weekdays.intersection(1...7)
        var day = start
        while allows(day) {
            if !occupied.contains(day), !isPaused(day), preferred.isEmpty || preferred.contains(day.weekday(in: calendar)) {
                return day
            }
            day = day.adding(1, calendar: calendar)
        }
        return nil
    }
}

private extension TrainingSchedule.Entry {
    func archivedMiss() -> Self? {
        guard let latestMiss = missedDays.max() else { return nil }
        var archived = self
        archived.day = latestMiss
        archived.missedDays.remove(latestMiss)
        return archived
    }
}
