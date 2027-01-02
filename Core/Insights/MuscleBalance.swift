import Foundation

/// Muscle groups for the balance map.
enum Muscle: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case neck, chest, shoulders, triceps, traps, upperBack, lats, biceps, forearms, abs, obliques, lowerBack
    case glutes, quads, hamstrings, innerThighs, hipFlexors, calves

    var id: Self { self }

    var title: String {
        switch self {
        case .neck: return "Neck"
        case .chest: return "Chest"
        case .shoulders: return "Shoulders"
        case .triceps: return "Triceps"
        case .traps: return "Traps"
        case .upperBack: return "Upper back"
        case .lats: return "Lats"
        case .biceps: return "Biceps"
        case .forearms: return "Forearms"
        case .abs: return "Abs"
        case .obliques: return "Obliques"
        case .lowerBack: return "Lower back"
        case .glutes: return "Glutes"
        case .quads: return "Quads"
        case .hamstrings: return "Hamstrings"
        case .innerThighs: return "Inner thighs"
        case .hipFlexors: return "Hip flexors"
        case .calves: return "Calves"
        }
    }

    /// Seen from the front (else the back) on the body map.
    var isFront: Bool {
        switch self {
        case .neck, .chest, .shoulders, .biceps, .forearms, .abs, .obliques, .quads, .innerThighs, .hipFlexors: return true
        case .triceps, .traps, .upperBack, .lats, .lowerBack, .glutes, .hamstrings, .calves: return false
        }
    }

    /// Hard sets a week that keep a muscle growing for most people (lower end of the usual 10–20).
    static let weeklyTarget: Double = 8

    /// The neck only has stretches and posture moves, so it's never called under-trained.
    var hasWeeklyTarget: Bool { self != .neck }
}

/// Which muscles an exercise trains: primary 1, secondary ½.
enum MuscleMap {
    static func muscles(for exercise: Exercise) -> [Muscle: Double] {
        if let explicit = byID[exercise.id] ?? ExpandedCatalog.muscles[exercise.id] { return explicit }
        switch exercise.pattern {
        case .push: return [.chest: 1, .triceps: 0.5, .shoulders: 0.5]
        case .pull: return [.lats: 1, .upperBack: 1, .biceps: 0.5]
        case .squat: return [.quads: 1, .glutes: 0.5]
        case .hinge: return [.glutes: 1, .hamstrings: 1, .lowerBack: 0.5]
        case .lunge: return [.quads: 1, .glutes: 1, .hamstrings: 0.5]
        case .core: return [.abs: 1, .obliques: 0.5]
        case .conditioning: return [.calves: 0.5, .shoulders: 0.5, .quads: 0.5]
        case .locomotion, .mobility: return [:]
        }
    }

    private static let byID: [String: [Muscle: Double]] = [
        "push-up": [.chest: 1, .triceps: 0.5, .shoulders: 0.5, .abs: 0.5],
        "incline-push-up": [.chest: 1, .triceps: 0.5, .shoulders: 0.5],
        "db-floor-press": [.chest: 1, .triceps: 1, .shoulders: 0.5],
        "barbell-bench-press": [.chest: 1, .triceps: 1, .shoulders: 0.5],
        "db-shoulder-press": [.shoulders: 1, .triceps: 1, .upperBack: 0.5],
        "db-row": [.lats: 1, .upperBack: 1, .biceps: 0.5, .forearms: 0.5],
        "seated-cable-row": [.upperBack: 1, .lats: 1, .biceps: 0.5],
        "lat-pulldown": [.lats: 1, .biceps: 0.5, .upperBack: 0.5],
        "air-squat": [.quads: 1, .glutes: 0.5],
        "goblet-squat": [.quads: 1, .glutes: 1, .abs: 0.5],
        "barbell-back-squat": [.quads: 1, .glutes: 1, .lowerBack: 0.5],
        "leg-press": [.quads: 1, .glutes: 0.5],
        "reverse-lunge": [.quads: 1, .glutes: 1, .hamstrings: 0.5],
        "db-split-squat": [.quads: 1, .glutes: 1, .hamstrings: 0.5],
        "glute-bridge": [.glutes: 1, .hamstrings: 0.5],
        "glute-bridge-march": [.glutes: 1, .hamstrings: 0.5, .abs: 0.5],
        "db-rdl": [.hamstrings: 1, .glutes: 1, .lowerBack: 0.5, .forearms: 0.5],
        "barbell-deadlift": [.glutes: 1, .hamstrings: 1, .lowerBack: 1, .forearms: 0.5, .quads: 0.5, .traps: 0.5],
        "plank": [.abs: 1, .obliques: 0.5],
        "side-plank": [.obliques: 1, .abs: 0.5],
        "hollow-hold": [.abs: 1, .hipFlexors: 0.5],
        "reverse-crunch": [.abs: 1, .hipFlexors: 0.5],
        "dead-bug": [.abs: 1, .obliques: 0.5],
        "jumping-jacks": [.calves: 0.5, .shoulders: 0.5],
        "calf-raise": [.calves: 1],
        "chin-tuck": [.neck: 1],
        "neck-side-stretch": [.neck: 1, .traps: 0.5],
        "butterfly-stretch": [.innerThighs: 1],
    ]
}

struct MuscleBalance: Sendable {
    let workouts: [CompletedWorkout]
    var library: ExerciseLibrary = .bundled

    /// Weighted sets per muscle (primary 1, secondary ½) in [start, end), strength and core work only.
    func sets(from start: Date, to end: Date) -> [Muscle: Double] {
        var totals: [Muscle: Double] = [:]
        for workout in workouts where workout.date >= start && workout.date < end {
            for set in workout.log where !set.skipped {
                guard let exercise = library.exercise(id: set.exerciseID), exercise.kind != .mobility else { continue }
                for (muscle, share) in MuscleMap.muscles(for: exercise) {
                    totals[muscle, default: 0] += share
                }
            }
        }
        return totals
    }

    /// Average weekly sets per muscle over the last `weeks` weeks.
    func weeklyAverage(weeks: Int = 4, now: Date) -> [Muscle: Double] {
        let start = Self.windowStart(weeks: weeks, now: now)
        return sets(from: start, to: now.addingTimeInterval(1)).mapValues { $0 / Double(weeks) }
    }

    static func windowStart(weeks: Int, now: Date) -> Date {
        now.addingTimeInterval(-Double(weeks) * 7 * 86_400)
    }

    /// Muscles under the weekly target, least trained first (only when there's training to compare).
    func underTrained(weeks: Int = 4, now: Date) -> [Muscle] {
        let average = weeklyAverage(weeks: weeks, now: now)
        guard average.values.reduce(0, +) > 0 else { return [] }
        return Muscle.allCases
            .filter { $0.hasWeeklyTarget && (average[$0] ?? 0) < Muscle.weeklyTarget / 2 }
            .sorted { (average[$0] ?? 0) < (average[$1] ?? 0) }
    }

    /// 0…1 heat for the map: weekly average against the target.
    static func heat(_ weeklySets: Double) -> Double {
        min(max(weeklySets / Muscle.weeklyTarget, 0), 1)
    }

    /// Pairs of opposing muscles that are out of balance (one gets twice the other's sets or more).
    func imbalances(weeks: Int = 4, now: Date) -> [(strong: Muscle, weak: Muscle, ratio: Double)] {
        let average = weeklyAverage(weeks: weeks, now: now)
        let pairs: [(Muscle, Muscle)] = [(.chest, .upperBack), (.quads, .hamstrings), (.abs, .lowerBack), (.biceps, .triceps)]
        return pairs.compactMap { a, b in
            let x = average[a] ?? 0, y = average[b] ?? 0
            guard max(x, y) >= 2 else { return nil }
            if x >= 2 * max(y, 0.5) { return (a, b, y > 0 ? x / y : .infinity) }
            if y >= 2 * max(x, 0.5) { return (b, a, x > 0 ? y / x : .infinity) }
            return nil
        }
    }
}
