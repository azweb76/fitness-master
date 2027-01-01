import CryptoKit
import Foundation

/// The workouts assigned to a weekday run in order, one per occurrence of that weekday.
struct CustomTrainingPlan: Codable, Hashable, Identifiable, Sendable {
    struct Assignment: Codable, Hashable, Identifiable, Sendable {
        enum Source: Codable, Hashable, Sendable {
            case customWorkout(UUID)
            case template(WorkoutPlan)
        }

        var id = UUID()
        var kind: SessionKind
        var source: Source

        func savedWorkout(in library: [CustomWorkout]) -> CustomWorkout? {
            guard case .customWorkout(let id) = source else { return nil }
            return library.first { $0.id == id }
        }

        func workout(in library: [CustomWorkout]) -> WorkoutPlan? {
            switch source {
            case .customWorkout: savedWorkout(in: library)?.plan
            case .template(let plan): plan
            }
        }
    }

    var id = UUID()
    var name = ""
    var duration: TrainingPlanDuration = .ongoing
    var weekdays: [Int: [Assignment]] = [:]
    var updatedAt = Date()

    var trainingDays: Set<Int> {
        Set(weekdays.keys.filter { (1...7).contains($0) && weekdays[$0]?.isEmpty == false })
    }
}

struct CustomPlanRotation: Codable, Hashable, Sendable {
    let planID: UUID
    let start: TrainingDay
    var scheduledThrough: TrainingDay
    var updatedAt: Date

    /// Devices extending the same active rotation agree on the calendar occurrence ID.
    static func sessionID(programID: UUID, assignmentID: UUID, day: TrainingDay) -> UUID {
        let input = "\(programID.uuidString)/\(assignmentID.uuidString)/\(day.year)/\(day.month)/\(day.day)"
        let bytes = Array(SHA256.hash(data: Data(input.utf8)).prefix(16))
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5],
                           (bytes[6] & 0x0f) | 0x80, bytes[7], (bytes[8] & 0x3f) | 0x80, bytes[9],
                           bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}

extension TrainingData {
    /// The saved plans that use this workout on any weekday, sorted by name. Empty when it's in no plan.
    func plans(containing workoutID: UUID) -> [CustomTrainingPlan] {
        customTrainingPlans
            .filter { plan in
                plan.weekdays.values.joined().contains { assignment in
                    if case .customWorkout(let id) = assignment.source { return id == workoutID }
                    return false
                }
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var activeCustomPlan: CustomTrainingPlan? {
        guard let id = program?.customRotation?.planID else { return nil }
        return customTrainingPlans.first { $0.id == id }
    }

    /// Refresh unstarted occurrences from their current workout. Keep past appointments, completed
    /// and partial sessions, and manual moves of occurrences that are still in the rotation.
    mutating func refreshCustomPlan(_ plan: CustomTrainingPlan, now: Date, calendar: Calendar,
                                    activating: Bool = false, through requestedDay: TrainingDay? = nil,
                                    preserving startedSessionID: UUID? = nil) {
        let today = TrainingDay(now, calendar: calendar)
        let previous = activating ? nil : program
        let start = previous?.customRotation?.start ?? today
        let priorThrough = previous?.customRotation?.scheduledThrough ?? today
        let horizon = max(today.adding(55, calendar: calendar), priorThrough, requestedDay ?? today)
        let endDay = plan.duration.endDay ?? plan.duration.dayCount.map { start.adding(max(1, $0) - 1, calendar: calendar) }
        let through = min(horizon, endDay ?? horizon)
        let programID = previous?.id ?? UUID()
        let previousSessions = Dictionary((previous?.weeks.flatMap(\.sessions) ?? []).map { ($0.id, $0) },
                                          uniquingKeysWith: { first, _ in first })
        var protected = Set(workouts.compactMap(\.programSessionID)).union(importedSessionCredits.values.map(\.sessionID))
        if let startedSessionID { protected.insert(startedSessionID) }
        var schedule = trainingSchedule ?? TrainingSchedule(programID: programID, weekdays: [], updatedAt: now)
        let oldEntries = schedule.entries
        schedule.programID = programID
        schedule.weekdays = plan.trainingDays
        schedule.endDay = endDay

        var entries = oldEntries.compactMap { entry -> TrainingSchedule.Entry? in
            if entry.day < today || protected.contains(entry.id) { return entry }
            guard let missed = entry.missedDays.max() else { return nil }
            var archived = entry
            archived.day = missed
            archived.missedDays.remove(missed)
            return archived
        }
        let reservedDays = Set(entries.map(\.day))
        let protectedOccurrences = Set(oldEntries.compactMap { entry in
            previousSessions[entry.id] != nil && protected.contains(entry.id) ? entry.rotationDay : nil
        })
        let oldOccurrences = Dictionary(grouping: oldEntries.filter { previousSessions[$0.id] != nil }, by: { $0.rotationDay })
        let recentCutoff = today.adding(-55, calendar: calendar)
        var sessions = Dictionary(entries.compactMap { entry -> (UUID, ProgramSession)? in
            guard entry.day >= recentCutoff, let session = previousSessions[entry.id] else { return nil }
            return (entry.id, session)
        }, uniquingKeysWith: { first, _ in first })

        func weekNumber(_ day: TrainingDay) -> Int {
            let days = calendar.dateComponents([.day], from: start.date(in: calendar), to: day.date(in: calendar)).day ?? 0
            return max(0, days / 7) + 1
        }

        let workoutsByDay = plan.weekdays.mapValues { assignments in
            assignments.compactMap { assignment in
                assignment.workout(in: customWorkouts).map { (assignment, $0) }
            }
        }

        // Resolve existing manual moves first so a new occurrence cannot claim a moved session’s date.
        var occupied = reservedDays
        let manuallyMoved = oldEntries.filter {
            guard let original = $0.rotationDay else { return false }
            return original != $0.day && $0.day >= today && !protected.contains($0.id)
                && previousSessions[$0.id] != nil && schedule.allows($0.day) && !schedule.isPaused($0.day)
        }
        let movedFrom = manuallyMoved.map { $0.rotationDay ?? $0.day }.min() ?? today
        var day = max(start, min(today, movedFrom))
        var pending: [(TrainingDay, ProgramSession, TrainingSchedule.Entry)] = []
        while day <= through {
            let week = weekNumber(day)
            if !protectedOccurrences.contains(day), !schedule.isPaused(day),
               let rotation = workoutsByDay[day.weekday(in: calendar)], !rotation.isEmpty {
                let (assignment, workout) = rotation[(week - 1) % rotation.count]
                let match = oldOccurrences[day]?.first { entry in
                    entry.day >= today && previousSessions[entry.id]?.customAssignmentID == assignment.id
                }
                if day >= today || match != nil {
                    let id = match?.id ?? CustomPlanRotation.sessionID(programID: programID, assignmentID: assignment.id, day: day)
                    let saved = assignment.savedWorkout(in: customWorkouts)
                    let kind = saved?.kind ?? assignment.kind
                    let session = ProgramSession(id: id, kind: kind, plan: workout,
                                                 customAssignmentID: assignment.id, equipmentLocationID: saved?.equipmentLocationID)
                    let destination = match.flatMap { entry in
                        schedule.allows(entry.day) && !schedule.isPaused(entry.day) ? entry.day : nil
                    } ?? day
                    let entry = TrainingSchedule.Entry(id: id, kind: kind, day: destination,
                        missedDays: match?.missedDays ?? [], workoutTitle: workout.title, rotationDay: day)
                    pending.append((day, session, entry))
                }
            }
            day = day.adding(1, calendar: calendar)
        }
        for (_, session, entry) in pending.sorted(by: { lhs, rhs in
            let leftMoved = lhs.0 != lhs.2.day
            let rightMoved = rhs.0 != rhs.2.day
            return leftMoved == rightMoved ? lhs.0 < rhs.0 : leftMoved
        }) where occupied.insert(entry.day).inserted {
            entries.removeAll { $0.id == entry.id }
            entries.append(entry)
            sessions[session.id] = session
        }
        schedule.entries = entries.sorted { $0.day == $1.day ? $0.id.uuidString < $1.id.uuidString : $0.day < $1.day }
        let sessionsByWeek = Dictionary(grouping: schedule.entries.compactMap { entry in
            sessions[entry.id].map { (weekNumber(entry.rotationDay ?? entry.day), $0) }
        }, by: { $0.0 })
        let weeks = sessionsByWeek.keys.sorted().map { number in
            ProgramWeek(number: number, isDeload: false, sessions: sessionsByWeek[number, default: []].map { $0.1 })
        }
        if !activating, previous?.title == plan.name, previous?.weeks == weeks, priorThrough == through,
           trainingSchedule == schedule, profile.planDuration == plan.duration { return }
        schedule.updatedAt = now
        schedule.revision = UUID()
        trainingSchedule = schedule
        program = Program(id: programID, title: plan.name, weeks: weeks,
                          customRotation: CustomPlanRotation(planID: plan.id, start: start,
                                                             scheduledThrough: through, updatedAt: now))
        if activating { programStartedAt = now }
        profile.planDuration = plan.duration
    }
}
