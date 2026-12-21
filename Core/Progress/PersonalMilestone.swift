import Foundation

enum MilestoneMetric: String, CaseIterable, Codable, Hashable, Sendable {
    case pushUps, hold, weight, workouts, distance, event, consistency

    var needsExercise: Bool { self == .hold || self == .weight }
    var requiresInteger: Bool { self != .weight && self != .distance }

    func storedTarget(_ value: Double, units: UnitSystem) -> Double {
        switch self {
        case .weight: units == .imperial ? value / BodyComposition.poundsPerKilogram : value
        case .distance: units.meters(fromDisplay: value)
        default: value
        }
    }

    func displayValue(_ value: Double, units: UnitSystem) -> Double {
        switch self {
        case .weight: units == .imperial ? value * BodyComposition.poundsPerKilogram : value
        case .distance: units.displayDistance(meters: value)
        default: value
        }
    }
}

struct MilestoneTarget: Codable, Hashable, Sendable {
    var metric: MilestoneMetric
    var amount: Double
    var exerciseID: String? = nil

    var isValid: Bool {
        guard amount.isFinite, amount > 0, !metric.requiresInteger || amount.rounded() == amount else {
            return false
        }
        if metric == .event { return amount == 1 }
        guard metric.needsExercise else { return true }
        guard let exerciseID, let exercise = ExerciseLibrary.bundled.exercise(id: exerciseID) else { return false }
        return metric == .weight ? exercise.isWeighted : exercise.metric == .duration && exercise.kind != .cardio
    }
}

struct PersonalMilestone: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var title: String
    var target: MilestoneTarget
    var targetSetAt: Date
    var updatedAt: Date
    var revision = UUID()

    static func newest(_ a: Self, _ b: Self) -> Self {
        if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt ? a : b }
        return a.revision.uuidString >= b.revision.uuidString ? a : b
    }
}

/// The original award is independent of later edits and survives removal from the active list.
struct MilestoneAward: Codable, Hashable, Sendable {
    var title: String
    var target: MilestoneTarget
    var earnedAt: Date
    var revision: UUID

    static func earliest(_ a: Self, _ b: Self) -> Self {
        if a.earnedAt != b.earnedAt { return a.earnedAt < b.earnedAt ? a : b }
        return a.revision.uuidString <= b.revision.uuidString ? a : b
    }
}

struct MilestoneProgress {
    let value: Double
    let reachedAt: Date?
}

/// Evaluates saved activity in chronological order and records the first threshold crossing.
struct MilestoneActivity {
    var log: TrainingLog
    var benchmarks: [BenchmarkResult]
    var legacyUnits: UnitSystem
    var now: Date

    func progress(for target: MilestoneTarget) -> MilestoneProgress {
        if target.metric == .consistency { return consistency(target: target.amount) }
        let chronological = observations(for: target).filter { $0.date <= now && $0.value.isFinite && $0.value > 0 }
            .sorted { $0.date < $1.date }
        var value = 0.0
        var reachedAt: Date?
        for observation in chronological {
            switch target.metric {
            case .workouts:
                value += 1
            default:
                value = max(value, observation.value)
            }
            // Conversions between kg and lb can introduce a fractional rounding difference.
            if reachedAt == nil, value >= target.amount || abs(value - target.amount) < target.amount * 1e-10 {
                reachedAt = observation.date
            }
        }
        return MilestoneProgress(value: value, reachedAt: reachedAt)
    }

    private func consistency(target: Double) -> MilestoneProgress {
        let sessions = log.workouts.map { ($0.date, $0.summary.endedAt) }
            + log.external.map { ($0.startDate, $0.endDate) }
        var firstFinishByWeek: [Date: Date] = [:]
        for (start, end) in sessions where end <= now {
            guard let week = log.calendar.dateInterval(of: .weekOfYear, for: start)?.start else { continue }
            firstFinishByWeek[week] = min(firstFinishByWeek[week] ?? end, end)
        }
        var previousWeek: Date?
        var streak = 0.0
        var best = 0.0
        var streakFinishedAt = Date.distantPast
        var reachedAt: Date?
        for week in firstFinishByWeek.keys.sorted() {
            guard let finished = firstFinishByWeek[week] else { continue }
            let nextWeek = previousWeek.flatMap { log.calendar.date(byAdding: .weekOfYear, value: 1, to: $0) }
            if week != nextWeek {
                streak = 0
                streakFinishedAt = .distantPast
            }
            streak += 1
            best = max(best, streak)
            streakFinishedAt = max(streakFinishedAt, finished)
            if streak >= target { reachedAt = min(reachedAt ?? streakFinishedAt, streakFinishedAt) }
            previousWeek = week
        }
        return MilestoneProgress(value: best, reachedAt: reachedAt)
    }

    private func observations(for target: MilestoneTarget) -> [(date: Date, value: Double)] {
        switch target.metric {
        case .event, .consistency:
            return []
        case .workouts, .distance:
            let records = Dictionary(log.workouts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let external = Dictionary(log.external.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return records.values.map { ($0.summary.endedAt, target.metric == .distance ? $0.route?.distanceMeters ?? 0 : 1) }
                + external.values.filter { records[$0.id] == nil }.map {
                    ($0.endDate, target.metric == .distance ? $0.distanceMeters ?? 0 : 1)
                }
        case .pushUps, .hold, .weight:
            let exerciseID = target.metric == .pushUps ? ExerciseLibrary.ID.pushUp : target.exerciseID
            var values: [(Date, Double)] = log.workouts.flatMap { workout in
                workout.log.compactMap { set in
                    guard !set.skipped, set.exerciseID == exerciseID, let result = set.result else { return nil }
                    let value: Double?
                    switch target.metric {
                    case .pushUps: value = result.reps.map(Double.init)
                    case .hold: value = result.durationSeconds.map(Double.init)
                    case .weight:
                        guard (result.reps ?? 0) > 0 || (result.durationSeconds ?? 0) > 0 else { return nil }
                        value = result.weight.map { target.metric.storedTarget($0, units: workout.replay?.units ?? workout.loggedWeightUnits ?? legacyUnits) }
                    default: return nil
                    }
                    return value.map { (set.endedAt, $0) }
                }
            }
            for benchmark in benchmarks where benchmark.isMeasured {
                if target.metric == .pushUps, let reps = benchmark.pushUps { values.append((benchmark.date, Double(reps))) }
                if target.metric == .hold, exerciseID == ExerciseLibrary.ID.plank, let seconds = benchmark.plankSeconds {
                    values.append((benchmark.date, Double(seconds)))
                }
            }
            return values
        }
    }
}

extension TrainingData {
    mutating func awardMilestones(external: [ExternalWorkout], now: Date = Date()) {
        let pending = milestones.values.filter { milestoneAwards[$0.id] == nil && $0.target.isValid }
        guard !pending.isEmpty else { return }
        let activity = MilestoneActivity(log: TrainingLog(workouts: workouts, external: external),
                                         benchmarks: benchmarks, legacyUnits: profile.units, now: now)
        for milestone in pending {
            guard let reachedAt = activity.progress(for: milestone.target).reachedAt else { continue }
            milestoneAwards[milestone.id] = MilestoneAward(title: milestone.title, target: milestone.target,
                                                            earnedAt: max(reachedAt, milestone.targetSetAt),
                                                            revision: milestone.revision)
        }
    }

    mutating func preserveLoggedWeightUnits(_ units: UnitSystem) {
        for index in workouts.indices where workouts[index].loggedWeightUnits == nil && workouts[index].replay?.units == nil
            && workouts[index].log.contains(where: { $0.result?.weight != nil }) {
            workouts[index].loggedWeightUnits = units
        }
    }
}
