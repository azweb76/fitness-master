import Foundation

/// Selects the first action independently of layout or device size.
struct TodayPlan {
    enum Action: Equatable {
        case benchmark
        case buildPlan
        case session(ProgramSession, week: Int, weeks: Int, remaining: WorkoutPlan, partial: Bool)
        case nextBlock(ProgramLevel)
        case calendar(TrainingSchedule.Status)
    }

    let action: Action

    init(data: TrainingData, now: Date = Date(), calendar: Calendar = .current) {
        if data.planHasEnded(on: now, calendar: calendar) {
            action = .calendar(.planEnded)
            return
        }
        if data.usesSavedPlans,
           !data.customTrainingPlans.contains(where: { data.isPlanRunning($0, on: now, calendar: calendar) }) {
            action = .buildPlan
            return
        }
        guard data.usesSavedPlans || data.programBenchmark != nil || data.program?.customRotation != nil else {
            action = .benchmark
            return
        }
        guard let program = data.program else {
            action = .buildPlan
            return
        }
        let log = TrainingLog(workouts: data.workouts, importedCredits: data.importedSessionCredits, calendar: calendar)
        if let next = data.scheduledSession(on: now, calendar: calendar) {
            action = .session(next.session, week: next.week, weeks: program.weeks.count,
                              remaining: log.prescription(for: next.session).plan,
                              partial: next.session.kind != .benchmark && log.programStatus(for: next.session.id) == .partial)
        } else if let schedule = data.activeSchedule,
                  data.usesSavedPlans || data.profile.planDuration != nil || log.nextSession(in: program) != nil {
            let today = TrainingDay(now, calendar: calendar)
            if schedule.isPaused(today) {
                action = .calendar(.paused)
            } else if schedule.entries.contains(where: { $0.day == today && log.programStatus(for: $0.id).isComplete }) {
                action = .calendar(.complete)
            } else {
                action = .calendar(.rest)
            }
        } else {
            action = .nextBlock(program.resolvedLevel.next)
        }
    }
}
