import Foundation

struct CoachTimeBudget: Codable {
    let date: Date
    let minutes: Int

    func value(on day: Date, calendar: Calendar = .current) -> Int? {
        calendar.isDate(date, inSameDayAs: day) ? minutes : nil
    }
}

struct CoachSessionDeferral: Codable {
    let date: Date
    let sessionID: UUID

    func value(on day: Date, calendar: Calendar = .current) -> UUID? {
        calendar.isDate(date, inSameDayAs: day) ? sessionID : nil
    }
}

extension AppModel {
    func dailyRecommendation(now: Date = Date()) -> DailyCoach.Recommendation {
        DailyCoach.recommend(.init(
            data: training.data, now: now,
            needsWorkoutRecovery: workoutRecovery != .none,
            allowsHealthInputs: training.allowsOwnerServices,
            external: training.allowsOwnerServices ? health.externalWorkouts : [],
            readiness: workoutReadiness,
            heat: heat.currentAdvice,
            availableMinutes: coachTimeBudget?.value(on: now),
            deferredSessionID: coachDeferral?.value(on: now)))
    }

    func takeCoachAction(_ action: DailyCoach.Action) {
        switch action {
        case .recover, .calendar: selectedTab = .today
        case .benchmark: startBenchmark()
        case .buildPlan: training.rebuildProgram(goalMinutes: dailyGoalMinutes)
        case .nextBlock: training.rebuildProgram(goalMinutes: dailyGoalMinutes, advance: true)
        case .session(let session): start(session.scheduled)
        case .indoors(let session): startIndoors(session.scheduled)
        case .shortened(let session, let indoors, let minutes):
            startShortenedSession(session.scheduled, indoors: indoors, minutes: minutes)
        case .routine(let routine): start(quick: routine.plan, source: routine.source)
        case .deferSession(let session): deferCoachSession(session.scheduled.id)
        case .browse: selectedTab = .train
        }
    }

    func coachWidgetSnapshot(now: Date = Date()) -> PhoneWidgetSnapshot? {
        guard training.allowsOwnerServices else { return nil }
        let log = training.log(including: health.externalWorkouts)
        let recommendation = dailyRecommendation(now: now)
        let readiness = insights.readinessToday
        let dependsOnHeat = recommendation.reasons.contains(.outdoorHeat)
        return PhoneWidgetSnapshot(
            updatedAt: now, streak: log.streak(now: now), minutesToday: log.minutes(on: now), goalMinutes: dailyGoalMinutes,
            nextWorkout: training.data.hasCompletedOnboarding ? CoachCopy.title(recommendation.primary) : nil,
            nextWorkoutDetail: training.data.hasCompletedOnboarding ? coachWorkoutDetail(recommendation.primary) : nil,
            readinessScore: readiness?.score, readinessTitle: readiness?.level.title,
            recommendationExpiresAt: dependsOnHeat ? heat.adviceExpiresAt : nil)
    }

    func coachWorkoutDetail(_ action: DailyCoach.Action) -> String? {
        func prepared(_ plan: WorkoutPlan, indoors: Bool = false) -> WorkoutPlan {
            EquipmentPrescription(plan: plan, targets: nil, profile: training.profile,
                                  equipment: training.profile.equipment, indoors: indoors).plan
        }
        switch action {
        case .session(let session):
            return CoachCopy.durationAndExercises(session.scheduled.kind == .benchmark ? session.remaining : prepared(session.remaining))
        case .indoors(let session):
            return CoachCopy.durationAndExercises(prepared(session.remaining, indoors: true))
        case .routine(let routine):
            return CoachCopy.durationAndExercises(prepared(routine.plan))
        case .shortened(let session, let indoors, let minutes):
            return WorkoutDurationAdapter.option(for: prepared(session.remaining, indoors: indoors), minutes: minutes)
                .map { CoachCopy.durationAndExercises($0.plan) }
        default: return nil
        }
    }
}
