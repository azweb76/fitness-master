import Foundation

/// Selects a recommendation from the current plan and existing stand-alone routines.
enum DailyCoach {
    struct Context {
        let data: TrainingData
        let now: Date
        var calendar: Calendar = .current
        var needsWorkoutRecovery = false
        var allowsHealthInputs = false
        var external: [ExternalWorkout] = []
        var readiness: Readiness.Level?
        var heat: HeatAdvice?
        var availableMinutes: Int?
        var deferredSessionID: UUID?
        var allowsBuiltInRoutines = true
    }

    struct Session: Equatable {
        let scheduled: ProgramSession
        let week: Int
        let weeks: Int
        let remaining: WorkoutPlan
        let partial: Bool
    }

    enum Routine: Equatable {
        case fiveMinutes, mobility, deskReset

        var plan: WorkoutPlan {
            switch self {
            case .fiveMinutes: QuickWorkouts.justFive
            case .mobility: QuickWorkouts.mobility
            case .deskReset: QuickWorkouts.deskReset
            }
        }

        var source: WorkoutCatalogID {
            switch self {
            case .fiveMinutes: .builtIn(.justFive)
            case .mobility: .builtIn(.mobility)
            case .deskReset: .builtIn(.deskReset)
            }
        }
    }

    enum Action: Equatable {
        case recover
        case benchmark
        case buildPlan
        case nextBlock(ProgramLevel)
        case calendar(TrainingSchedule.Status)
        case session(Session)
        case indoors(Session)
        case shortened(Session, indoors: Bool, minutes: Int)
        case routine(Routine)
        case deferSession(Session)
        case browse
    }

    enum Reason: Equatable {
        case interruptedWorkout, benchmarkNeeded, planNeeded, blockComplete, scheduled, remainingSets, scheduledRetest
        case equipmentUnavailable, soreSpotConflict, lowImpactUnavailable, soreSpotSwaps, lowImpactSwaps
        case lowSpinalLoadUnavailable, lowSpinalLoadSwaps
        case lowReadiness, recentTraining, similarActivityToday, returningAfterGap, buildBackUp
        case outdoorHeat, limitedTime(Int), sessionDeferred, datedSessionDeferred
        case previousHighEffort, previousDiscomfort
    }

    struct Recommendation: Equatable {
        let primary: Action
        let reasons: [Reason]
        let alternatives: [Action]
        /// A proposed window to use the outdoor plan later, when the current heat check offers one.
        var coolerWindow: CoolerWindow?
    }

    static func recommend(_ context: Context, library: ExerciseLibrary = .bundled) -> Recommendation {
        if context.needsWorkoutRecovery {
            return Recommendation(primary: .recover, reasons: [.interruptedWorkout], alternatives: [])
        }

        let data = context.data
        let readiness = context.allowsHealthInputs ? context.readiness : nil
        let external = context.allowsHealthInputs ? context.external : []
        let log = TrainingLog(workouts: data.workouts, external: external, calendar: context.calendar)
        let minutes = context.availableMinutes.flatMap { $0 > 0 ? $0 : nil }

        func requirements(_ plan: WorkoutPlan) -> WorkoutRequirements {
            WorkoutRequirements(plan: plan, profile: data.profile, library: library)
        }
        func eligible(_ needs: WorkoutRequirements) -> Bool {
            needs.fitsEquipment && needs.avoidsSoreSpots
                && (!data.profile.lowImpact || needs.isLowImpact)
                && (!data.profile.lowSpinalLoad || needs.isLowSpinalLoad)
        }
        func routine(easier: Bool, avoiding discomfort: Set<SoreSpot> = []) -> Action? {
            guard context.allowsBuiltInRoutines else { return nil }
            let ordered: [Routine] = easier ? [.mobility, .deskReset] : [.fiveMinutes, .deskReset, .mobility]
            return ordered.first {
                let needs = requirements(WorkoutPreparation($0.plan, profile: data.profile, library: library).plan)
                let avoidsReportedSpots = needs.exerciseIDs.allSatisfy { id in
                    guard let exercise = library.exercise(id: id) else { return false }
                    return JointLoad.spots(for: exercise).isDisjoint(with: discomfort)
                }
                return eligible(needs) && avoidsReportedSpots && minutes.map { needs.seconds <= Double($0) * 60 } != false
            }.map(Action.routine)
        }
        func choice(_ primary: Action, _ reasons: [Reason], _ alternatives: [Action?] = [],
                    cooler: CoolerWindow? = nil) -> Recommendation {
            var unique: [Action] = []
            for action in alternatives.compactMap({ $0 }) where action != primary && !unique.contains(action) {
                unique.append(action)
            }
            return Recommendation(primary: primary, reasons: reasons, alternatives: Array(unique.prefix(3)), coolerWindow: cooler)
        }

        let session: Session
        switch TodayPlan(data: data, now: context.now, calendar: context.calendar).action {
        case .calendar(let status):
            return choice(.calendar(status), [], [routine(easier: true), .browse])
        case .benchmark:
            if let minutes, minutes < 25 {
                return choice(routine(easier: readiness == .low) ?? .browse, [.limitedTime(minutes)], [.benchmark])
            }
            return choice(.benchmark, [.benchmarkNeeded], [routine(easier: readiness == .low)])
        case .buildPlan:
            return choice(.buildPlan, [.planNeeded])
        case .nextBlock(let level):
            return choice(.nextBlock(level), [.blockComplete])
        case .session(let scheduled, let week, let weeks, let remaining, let partial):
            session = Session(scheduled: scheduled, week: week, weeks: weeks, remaining: remaining, partial: partial)
        }
        let planned = Action.session(session)
        let deferredReason: Reason = data.activeSchedule == nil ? .sessionDeferred : .datedSessionDeferred
        if session.scheduled.kind == .benchmark {
            if let minutes, minutes < 25 {
                return choice(routine(easier: readiness == .low) ?? .browse, [.limitedTime(minutes)], [planned])
            }
            return choice(planned, [.scheduledRetest], [routine(easier: readiness == .low)])
        }

        guard let location = data.profile.workoutEquipmentLocation(session.scheduled.equipmentLocationID) else {
            return choice(.browse, [.equipmentUnavailable], [planned])
        }
        var workoutProfile = data.profile
        workoutProfile.setDefaultEquipmentLocation(location.id)
        let prepared = EquipmentPrescription(plan: session.remaining, targets: nil, profile: workoutProfile,
                                             equipment: location.equipment, library: library)
        let needs = WorkoutRequirements(plan: prepared.plan, profile: workoutProfile, library: library)
        let activity = activitySignals(for: session, plan: prepared.plan, requirements: needs,
                                       log: log, now: context.now, library: library)
        let feedback = recentRelevantFeedback(data: data, exerciseIDs: needs.exerciseIDs, now: context.now)
        let matchingDiscomfort = Set(needs.exerciseIDs.compactMap { library.exercise(id: $0) }
            .flatMap { JointLoad.spots(for: $0) }).intersection(feedback?.discomfort ?? [])
        var feedbackReasons: [Reason] = []
        if !matchingDiscomfort.isEmpty { feedbackReasons.append(.previousDiscomfort) }
        if feedback?.reportedHighEffort == true { feedbackReasons.append(.previousHighEffort) }
        let easier = readiness == .low || activity.similarToday || activity.returning || !feedbackReasons.isEmpty
        let lighter = routine(easier: easier, avoiding: matchingDiscomfort)
        let mayDefer = activity.similarToday || activity.returning
        let deferChoice: Action? = mayDefer ? .deferSession(session) : nil
        var adjustments: [Reason] = []
        if !prepared.soreSpotChanges.isEmpty { adjustments.append(.soreSpotSwaps) }
        if !prepared.lowImpactChanges.isEmpty { adjustments.append(.lowImpactSwaps) }
        if !prepared.spinalLoadChanges.isEmpty { adjustments.append(.lowSpinalLoadSwaps) }
        if !prepared.canStart || !eligible(needs) {
            let reason: Reason
            if !prepared.changes.isEmpty { reason = .equipmentUnavailable }
            else if !needs.avoidsSoreSpots || !prepared.soreSpotChanges.isEmpty { reason = .soreSpotConflict }
            else if data.profile.lowSpinalLoad, !needs.isLowSpinalLoad || !prepared.spinalLoadChanges.isEmpty {
                reason = .lowSpinalLoadUnavailable
            }
            else { reason = .lowImpactUnavailable }
            return choice(lighter ?? .browse, [reason] + feedbackReasons, [reason == .equipmentUnavailable ? planned : .browse])
        }

        if needs.isOutdoor, let heat = context.heat, heat.suggestion != .goNow {
            let cooler = heat.coolerWindow.flatMap { $0.end > context.now ? $0 : nil }
            let indoor = EquipmentPrescription(plan: session.remaining, targets: nil, profile: workoutProfile,
                                                equipment: location.equipment, indoors: true, library: library)
            let indoorNeeds = WorkoutRequirements(plan: indoor.plan, profile: workoutProfile, library: library)
            let safeIndoor = indoor.canStart && eligible(indoorNeeds) && !indoorNeeds.isOutdoor
            if safeIndoor {
                if !feedbackReasons.isEmpty, let lighter {
                    return choice(lighter, [.outdoorHeat] + feedbackReasons, [.indoors(session)], cooler: cooler)
                }
                if let minutes, indoorNeeds.seconds > Double(minutes) * 60 {
                    let preparedIndoor = indoor.plan
                    if !(readiness == .low && activity.recentLoad),
                       WorkoutDurationAdapter.option(for: preparedIndoor, minutes: minutes, library: library) != nil {
                        return choice(.shortened(session, indoors: true, minutes: minutes), [.outdoorHeat, .limitedTime(minutes)] + feedbackReasons,
                                      [.indoors(session), lighter], cooler: cooler)
                    }
                    return choice(lighter ?? .browse, [.outdoorHeat, .limitedTime(minutes)] + feedbackReasons,
                                  [.indoors(session)], cooler: cooler)
                }
                if readiness == .low, activity.recentLoad, let lighter {
                    return choice(lighter, [.outdoorHeat, .lowReadiness, .recentTraining], [.indoors(session)], cooler: cooler)
                }
                if context.deferredSessionID == session.scheduled.id {
                    return choice(lighter ?? .browse, [deferredReason, .outdoorHeat] + feedbackReasons,
                                  [.indoors(session)], cooler: cooler)
                }
                return choice(.indoors(session), [.outdoorHeat] + adjustments + feedbackReasons,
                              [lighter, deferChoice], cooler: cooler)
            }
            return choice(lighter ?? .browse, [.outdoorHeat] + feedbackReasons, [.browse], cooler: cooler)
        }

        if context.deferredSessionID == session.scheduled.id {
            return choice(lighter ?? .browse, [deferredReason] + feedbackReasons, [planned])
        }
        if !feedbackReasons.isEmpty, let lighter {
            return choice(lighter, feedbackReasons, [planned, deferChoice])
        }
        if let minutes, needs.seconds > Double(minutes) * 60 {
            if !(readiness == .low && activity.recentLoad),
               WorkoutDurationAdapter.option(for: prepared.plan, minutes: minutes, library: library) != nil {
                return choice(.shortened(session, indoors: false, minutes: minutes), [.limitedTime(minutes)] + adjustments + feedbackReasons,
                              [planned, lighter])
            }
            return choice(lighter ?? .browse, [.limitedTime(minutes)] + feedbackReasons, [planned])
        }
        if readiness == .low, activity.recentLoad, let lighter {
            return choice(lighter, [.lowReadiness, .recentTraining], [planned, deferChoice])
        }

        var reasons: [Reason] = [session.partial ? .remainingSets : .scheduled]
        if activity.similarToday { reasons.append(.similarActivityToday) }
        else if activity.returning { reasons.append(.returningAfterGap) }
        if readiness == .low { reasons.append(.lowReadiness) }
        if needs.exerciseIDs.contains(where: { Progression.nextStep(for: $0, lastSession: log.lastSets(of: $0)) == -1 }) {
            reasons.append(.buildBackUp)
        }
        return choice(planned, reasons + adjustments + feedbackReasons, [lighter, deferChoice])
    }

    private static func recentRelevantFeedback(data: TrainingData, exerciseIDs: Set<String>, now: Date) -> WorkoutFeedback? {
        guard let last = data.workouts.filter({ workout in
            workout.summary.endedAt <= now && workout.summary.endedAt >= now.addingTimeInterval(-7 * 86_400) &&
                workout.kind != .benchmark && workout.log.contains { !$0.skipped && exerciseIDs.contains($0.exerciseID) }
        }).max(by: {
            let a = $0.summary.endedAt, b = $1.summary.endedAt
            return a == b ? $0.id.uuidString < $1.id.uuidString : a < b
        }) else { return nil }
        return data.workoutFeedback[last.id]?.feedback
    }

    private static func activitySignals(for session: Session, plan: WorkoutPlan, requirements: WorkoutRequirements,
                                        log: TrainingLog, now: Date, library: ExerciseLibrary)
        -> (recentLoad: Bool, similarToday: Bool, returning: Bool) {
        let recentSince = now.addingTimeInterval(-36 * 3600)
        let strength = session.scheduled.kind == .strengthA || session.scheduled.kind == .strengthB
        let cardio = session.scheduled.kind == .cardio || session.scheduled.kind == .easy ||
            session.scheduled.kind == .zoneTwo || (!strength && plan.blocks.contains {
                $0.section == .main && library.exercise(id: $0.exerciseID)?.kind == .cardio
            })
        let cardioSymbols: Set<String> = ["figure.run", "figure.walk", "figure.hiking", "figure.outdoor.cycle",
                                          "figure.pool.swim", "figure.elliptical", "figure.rower", "figure.stair.stepper"]
        let strengthSymbols: Set<String> = ["figure.strengthtraining.traditional", "figure.strengthtraining.functional"]
        func similar(_ event: ExternalWorkout) -> Bool {
            (cardio && (event.isRun || cardioSymbols.contains(event.symbol))) || (strength && strengthSymbols.contains(event.symbol))
        }

        let external = log.external.filter { $0.endDate > recentSince && $0.endDate <= now && $0.durationSeconds >= 20 * 60 }
        let similarToday = external.contains { log.calendar.isDate($0.endDate, inSameDayAs: now) && similar($0) }
        let recentInternal = log.workouts.contains { workout in
            guard workout.summary.endedAt > recentSince, workout.summary.endedAt <= now,
                  workout.programSessionID != session.scheduled.id else { return false }
            let sets = workout.log.filter { !$0.skipped }
            let overlap = sets.count { set in
                guard let move = library.exercise(id: set.exerciseID) else { return false }
                return (cardio && move.kind == .cardio) ||
                    (strength && move.kind == .strength && !requirements.muscles.isDisjoint(with: MuscleMap.muscles(for: move).keys))
            }
            return overlap >= 6 || (overlap > 0 && (workout.minutes >= 20 || sets.contains { ($0.result?.rpe ?? 0) >= 8 }))
        }
        let returning = log.history.first { $0.date <= now }
            .map { log.dayGap(from: $0.date, to: now) >= 7 } ?? false
        return (recentInternal || external.contains(where: similar), similarToday, returning)
    }
}
