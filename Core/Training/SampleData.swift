import Foundation

/// Eight weeks of believable training for previewing Insights before you have your own history.
/// Never saved: screens show it only while "Preview with sample data" is on and you have few workouts.
enum SampleData {
    static func workouts(now: Date = Date(), calendar: Calendar = .current) -> [CompletedWorkout] {
        let plan: [(String, [(String, Int, Double?)])] = [
            ("Strength A", [("goblet-squat", 10, 35), ("db-floor-press", 10, 30), ("db-row", 10, 30), ("plank", 0, nil)]),
            ("Strength B", [("db-rdl", 10, 35), ("db-shoulder-press", 10, 20), ("reverse-lunge", 10, nil), ("push-up", 12, nil)]),
            ("Strength A", [("goblet-squat", 10, 35), ("push-up", 12, nil), ("db-row", 10, 30), ("glute-bridge", 15, nil)]),
        ]
        var result: [CompletedWorkout] = []
        let today = calendar.startOfDay(for: now)
        var sessionIndex = 0
        for dayOffset in stride(from: 56, through: 1, by: -1) {
            guard let day = calendar.date(byAdding: .day, value: -dayOffset, to: today) else { continue }
            let weekday = calendar.component(.weekday, from: day)
            guard [2, 4, 6].contains(weekday) else { continue }   // Mon, Wed, Fri
            let week = Double((56 - dayOffset) / 7)
            let (title, exercises) = plan[sessionIndex % plan.count]
            sessionIndex += 1
            let start = day.addingTimeInterval(weekday == 4 ? 7 * 3600 : 18 * 3600)
            var log: [LoggedSet] = []
            var clock = start
            for (block, (id, baseReps, baseWeight)) in exercises.enumerated() {
                for set in 0..<3 {
                    let isHold = baseReps == 0
                    let reps = isHold ? nil : baseReps + Int(week / 3) - (set == 2 ? 1 : 0)
                    let weight = baseWeight.map { $0 + 5 * (week / 2).rounded(.down) }
                    let result = SetResult(reps: reps, durationSeconds: isHold ? 40 + Int(week) * 5 : nil, weight: weight,
                                           rpe: set == 2 ? 8 : 7)
                    let target: SetTarget = isHold ? .duration(seconds: 45) : .reps(baseReps)
                    log.append(LoggedSet(position: WorkoutPosition(block: block, set: set), exerciseID: id, target: target,
                                         result: result, skipped: false, startedAt: clock, endedAt: clock.addingTimeInterval(45)))
                    clock = clock.addingTimeInterval(120)
                }
            }
            let volume = log.reduce(0.0) { $0 + Double($1.result?.reps ?? 0) * ($1.result?.weight ?? 0) }
            let summary = WorkoutSummary(startedAt: start, endedAt: clock, activeSeconds: Int(clock.timeIntervalSince(start)),
                                         completedSets: log.count, skippedSets: 0, volume: volume, endedEarly: false)
            var workout = CompletedWorkout(kind: title == "Strength A" ? .strengthA : .strengthB, title: title,
                                           summary: summary, log: log)
            workout.heartRate = HeartRateStats(average: 118 - week, max: 162 - week, min: 78)
            workout.heartRateSummary = HeartRateSummary(zoneSeconds: [1: 300, 2: 600, 3: 600, 4: 240 + week * 10, 5: 30],
                                                        recoveryBpm: 22 + week)
            result.append(workout)
        }
        return result
    }
}
