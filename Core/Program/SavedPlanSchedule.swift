import Foundation

/// Each running plan has an independent weekday rotation and occurrence namespace.
struct SavedPlanRun: Codable, Hashable, Sendable {
    var namespace = UUID()
    var startedOn: TrainingDay?
    var offsets: [Int: Int] = [:]
    var elapsedDaysBeforeStart: Int?
    var updatedAt: Date

    func position(on day: TrainingDay, calendar: Calendar) -> Int {
        guard let startedOn else { return 0 }
        let weekday = day.weekday(in: calendar)
        let days = day.days(since: startedOn, calendar: calendar)
        return offsets[weekday, default: 0] + max(0, days / 7)
    }
}

extension TrainingData {
    var usesSavedPlans: Bool { savedPlanRuns != nil }

    func planEndDay(_ plan: CustomTrainingPlan, calendar: Calendar) -> TrainingDay? {
        if let legacy = plan.duration.endDay { return legacy }
        guard let count = plan.duration.dayCount, let run = savedPlanRuns?[plan.id],
              let start = run.startedOn else { return nil }
        let remaining = max(0, count) - (run.elapsedDaysBeforeStart ?? 0)
        return start.adding(remaining > 0 ? remaining - 1 : -1, calendar: calendar)
    }

    func isPlanRunning(_ plan: CustomTrainingPlan, on date: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard savedPlanRuns?[plan.id]?.startedOn != nil else { return false }
        let day = TrainingDay(date, calendar: calendar)
        return planEndDay(plan, calendar: calendar).map { day <= $0 } ?? true
    }

    func planTitle(for id: UUID?) -> String? {
        customTrainingPlans.first { $0.id == id }?.name
    }

    func programSession(id: UUID) -> ProgramSession? {
        program?.weeks.lazy.flatMap(\.sessions).first { $0.id == id }
    }

    /// The saved workout a calendar entry came from. An older entry can outlive its session, and is then found
    /// by its name, unless several saved workouts share it.
    func savedWorkout(for entry: TrainingSchedule.Entry) -> CustomWorkout? {
        if let session = programSession(id: entry.id) {
            guard let id = session.customAssignmentID else { return nil }
            return customTrainingPlans.lazy.flatMap { $0.weekdays.values.joined() }.first { $0.id == id }?
                .savedWorkout(in: customWorkouts)
        }
        guard let title = entry.workoutTitle else { return nil }
        let named = customWorkouts.filter { $0.plan.title == title }
        return named.count == 1 ? named.first : nil
    }

    /// Remove the former guided schedule and any plan that included a pre-built workout.
    /// Already logged workouts and historical calendar entries are retained.
    mutating func useSavedPlans(now: Date, calendar: Calendar, preserving startedID: UUID? = nil) {
        let obsolete = customTrainingPlans.filter { plan in
            plan.weekdays.values.joined().contains { assignment in
                if case .template = assignment.source { return true }
                return false
            }
        }
        let hasDatedPlans = customTrainingPlans.contains { $0.duration.endDay != nil }
        if usesSavedPlans, obsolete.isEmpty, !hasDatedPlans { return }
        let obsoleteIDs = Set(obsolete.map(\.id))
        removedBuiltInPlanIDs = (removedBuiltInPlanIDs ?? []).union(obsoleteIDs)
        customTrainingPlans.removeAll { obsoleteIDs.contains($0.id) }

        var runs = savedPlanRuns ?? [:]
        if !usesSavedPlans, let rotation = program?.customRotation,
           customTrainingPlans.contains(where: { $0.id == rotation.planID }) {
            runs[rotation.planID] = SavedPlanRun(namespace: program?.id ?? UUID(), startedOn: rotation.start, updatedAt: now)
            let ids = Set(program?.weeks.flatMap(\.sessions).map(\.id) ?? [])
            if var schedule = trainingSchedule {
                for index in schedule.entries.indices where ids.contains(schedule.entries[index].id) {
                    schedule.entries[index].planID = rotation.planID
                }
                trainingSchedule = schedule
            }
        }
        for id in obsoleteIDs { runs[id] = nil }
        savedPlanRuns = runs
        for index in customTrainingPlans.indices where customTrainingPlans[index].duration.endDay != nil {
            let run = runs[customTrainingPlans[index].id]
            let start = run?.startedOn ?? TrainingDay(run?.updatedAt ?? now, calendar: calendar)
            customTrainingPlans[index].duration = customTrainingPlans[index].duration.dayBased(startingOn: start, calendar: calendar)
            customTrainingPlans[index].updatedAt = max(customTrainingPlans[index].updatedAt, now)
        }
        rebuildSavedPlanSchedule(now: now, calendar: calendar, preserving: startedID)
    }

    mutating func startSavedPlan(_ plan: CustomTrainingPlan, now: Date, calendar: Calendar,
                                 preserving startedID: UUID? = nil) {
        let today = TrainingDay(now, calendar: calendar)
        var run = savedPlanRuns?[plan.id] ?? SavedPlanRun(updatedAt: now)
        if let count = plan.duration.dayCount, run.startedOn != nil || (run.elapsedDaysBeforeStart ?? 0) >= count {
            // Starting an expired plan starts a new full duration. A stopped plan resumes.
            run = SavedPlanRun(updatedAt: now)
        }
        let started = startedSavedSessionIDs(preserving: startedID)
        // Starting again on a day already trained should not skip the next rotation item.
        let alreadyStarted = trainingSchedule?.entries.contains {
            $0.planID == plan.id && $0.day == today && started.contains($0.id)
        } ?? false
        run.startedOn = alreadyStarted ? today.adding(1, calendar: calendar) : today
        run.updatedAt = now
        savedPlanRuns?[plan.id] = run
    }

    mutating func stopSavedPlan(_ plan: CustomTrainingPlan, now: Date, calendar: Calendar,
                                preserving startedID: UUID? = nil) {
        guard var run = savedPlanRuns?[plan.id], let first = run.startedOn else { return }
        let today = TrainingDay(now, calendar: calendar)
        let started = startedSavedSessionIDs(preserving: startedID)
        let startedToday = trainingSchedule?.entries.contains {
            $0.planID == plan.id && $0.rotationDay == today && started.contains($0.id)
        } ?? false
        for weekday in 1...7 {
            let distance = (today.weekday(in: calendar) - weekday + 7) % 7
            let daysBack = distance == 0 && !startedToday ? 7 : distance
            let last = today.adding(-daysBack, calendar: calendar)
            if last >= first { run.offsets[weekday] = run.position(on: last, calendar: calendar) + 1 }
        }
        let elapsed = max(0, today.days(since: first, calendar: calendar) + (startedToday ? 1 : 0))
        run.elapsedDaysBeforeStart = (run.elapsedDaysBeforeStart ?? 0) + elapsed
        run.startedOn = nil
        run.updatedAt = now
        savedPlanRuns?[plan.id] = run
    }

    private func startedSavedSessionIDs(preserving startedID: UUID?) -> Set<UUID> {
        var ids = Set(workouts.compactMap(\.programSessionID)).union(importedSessionCredits.values.map(\.sessionID))
        if let startedID { ids.insert(startedID) }
        return ids
    }

    mutating func rebuildSavedPlanSchedule(now: Date, calendar: Calendar, through requestedDay: TrainingDay? = nil,
                                          preserving startedID: UUID? = nil) {
        guard let runs = savedPlanRuns else { return }
        let today = TrainingDay(now, calendar: calendar)
        let horizon = max(today.adding(55, calendar: calendar), savedPlanCalendarThrough ?? today, requestedDay ?? today)
        let started = startedSavedSessionIDs(preserving: startedID)
        let previous = program
        let previousSessions = Dictionary((previous?.weeks.flatMap(\.sessions) ?? []).map { ($0.id, $0) },
                                          uniquingKeysWith: { first, _ in first })
        let programID = previous?.id ?? UUID()
        let plans = customTrainingPlans.filter { isPlanRunning($0, on: now, calendar: calendar) }
        var schedule = trainingSchedule ?? TrainingSchedule(programID: programID, weekdays: [], updatedAt: now)
        let old = schedule.entries
        schedule.programID = programID
        schedule.weekdays = plans.reduce(into: []) { $0.formUnion($1.trainingDays) }
        schedule.endDay = nil
        schedule.entries = old.compactMap { entry in
            if entry.day < today || started.contains(entry.id) { return entry }
            guard let missed = entry.missedDays.max() else { return nil }
            var archived = entry
            archived.day = missed
            archived.missedDays.remove(missed)
            return archived
        }
        let runningIDs = Set(plans.map(\.id))
        var sessions = previousSessions.filter { id, _ in
            old.contains { entry in
                guard entry.id == id, let planID = entry.planID else { return false }
                return started.contains(id) || (runningIDs.contains(planID) && entry.day < today
                    && entry.day >= today.adding(-55, calendar: calendar))
            }
        }

        for plan in plans {
            guard let run = runs[plan.id], let first = run.startedOn else { continue }
            let last = min(horizon, planEndDay(plan, calendar: calendar) ?? horizon)
            let oldPlanEntries = old.filter { $0.planID == plan.id }
            let naturalEntries = Dictionary(grouping: oldPlanEntries, by: { $0.rotationDay ?? $0.day })
            let occupied = Set(schedule.entries.filter { $0.planID == plan.id && $0.day >= today }.map(\.day))
            var candidates: [TrainingSchedule.Entry] = []
            let rotation = plan.weekdays.mapValues { assignments in
                assignments.compactMap { assignment in assignment.workout(in: customWorkouts).map { (assignment, $0) } }
            }
            // Previously moved sessions can have a rotation day earlier than today.
            let movedFrom = oldPlanEntries.filter { $0.day >= today }.compactMap(\.rotationDay).min() ?? today
            var day = max(first, min(today, movedFrom))
            while day <= last {
                defer { day = day.adding(1, calendar: calendar) }
                guard !schedule.isPaused(day), let options = rotation[day.weekday(in: calendar)], !options.isEmpty else { continue }
                let existing = naturalEntries[day] ?? []
                if existing.contains(where: { started.contains($0.id) }) { continue }
                let (assignment, workout) = options[run.position(on: day, calendar: calendar) % options.count]
                let match = existing.first {
                    $0.day >= today && previousSessions[$0.id]?.customAssignmentID == assignment.id
                }
                guard day >= today || match != nil else { continue }
                let id = match?.id ?? CustomPlanRotation.sessionID(programID: run.namespace, assignmentID: assignment.id, day: day)
                let destination = match.flatMap { entry in
                    entry.day <= last && !schedule.isPaused(entry.day) ? entry.day : nil
                } ?? day
                let saved = assignment.savedWorkout(in: customWorkouts)
                let kind = saved?.kind ?? assignment.kind
                let entry = TrainingSchedule.Entry(id: id, kind: kind, day: destination,
                    missedDays: match?.missedDays ?? [], workoutTitle: workout.title, rotationDay: day, planID: plan.id)
                candidates.append(entry)
                sessions[id] = ProgramSession(id: id, kind: kind, plan: workout,
                                              customAssignmentID: assignment.id, equipmentLocationID: saved?.equipmentLocationID)
            }
            var taken = occupied
            for entry in candidates.sorted(by: { lhs, rhs in
                let leftMoved = lhs.day != lhs.rotationDay
                let rightMoved = rhs.day != rhs.rotationDay
                return leftMoved == rightMoved ? lhs.day < rhs.day : leftMoved
            }) where taken.insert(entry.day).inserted {
                schedule.entries.removeAll { $0.id == entry.id }
                schedule.entries.append(entry)
            }
        }

        let names = Dictionary(customTrainingPlans.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        schedule.entries.sort { lhs, rhs in
            if lhs.day != rhs.day { return lhs.day < rhs.day }
            let left = lhs.planID.flatMap { names[$0] } ?? ""
            let right = rhs.planID.flatMap { names[$0] } ?? ""
            return left == right ? lhs.id.uuidString < rhs.id.uuidString : left < right
        }
        // The calendar owns the dates. The shared program carries prescriptions and session IDs
        // for the workout engine, reminder routing, and history credit.
        let datedSessions = schedule.entries.compactMap { entry in sessions[entry.id].map { (day: entry.day, session: $0) } }
        let weekGroups = Dictionary(grouping: datedSessions) { value in
            calendar.dateInterval(of: .weekOfYear, for: value.day.date(in: calendar))?.start ?? value.day.date(in: calendar)
        }
        let weeks = weekGroups.keys.sorted().enumerated().map { index, week in
            ProgramWeek(number: index + 1, isDeload: false, sessions: weekGroups[week, default: []].map(\.session))
        }
        if previous?.savedPlanCalendar == true, previous?.weeks == weeks,
           trainingSchedule == schedule, savedPlanCalendarThrough == horizon { return }
        schedule.updatedAt = now
        schedule.revision = UUID()
        trainingSchedule = schedule
        program = Program(id: programID, title: "Plans", weeks: weeks, savedPlanCalendar: true)
        savedPlanCalendarThrough = horizon
        if programStartedAt == nil { programStartedAt = now }
    }
}
