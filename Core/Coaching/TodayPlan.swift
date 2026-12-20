import Foundation

/// Selects the first action independently of layout or device size.
struct TodayPlan {
    enum Action: Equatable {
        case benchmark
        case buildPlan
        case session(ProgramSession, week: Int, weeks: Int, remaining: WorkoutPlan, partial: Bool)
        case nextBlock(ProgramLevel)
    }

    let action: Action

    init(data: TrainingData) {
        guard data.latestBenchmark != nil else {
            action = .benchmark
            return
        }
        guard let program = data.program else {
            action = .buildPlan
            return
        }
        let log = TrainingLog(workouts: data.workouts)
        if let next = log.nextSession(in: program) {
            action = .session(next.session, week: next.week, weeks: program.weeks.count,
                              remaining: log.prescription(for: next.session).plan,
                              partial: next.session.kind != .benchmark && log.programStatus(for: next.session.id) == .partial)
        } else {
            action = .nextBlock(program.resolvedLevel.next)
        }
    }
}
