import Foundation

/// Equipment an exercise needs. Bodyweight exercises need none.
enum Equipment: String, Codable, CaseIterable, Hashable, Sendable {
    case dumbbells
    case bench
    case pullUpBar
    case gym
    case barbell
    case kettlebell
    case bands

    var displayName: String {
        switch self {
        case .dumbbells: return "Dumbbells"
        case .bench: return "Bench"
        case .pullUpBar: return "Pull-up bar"
        case .gym: return "Gym machines"
        case .barbell: return "Barbell"
        case .kettlebell: return "Kettlebell"
        case .bands: return "Resistance bands"
        }
    }

    /// Gym access covers every kind of equipment.
    static func expanding(_ owned: Set<Equipment>) -> Set<Equipment> {
        owned.contains(.gym) ? Set(allCases) : owned
    }
}

enum ExerciseKind: String, Codable, CaseIterable, Hashable, Sendable {
    case strength
    case cardio
    case mobility
}

/// Movement pattern — used later to balance programs and find weak areas.
enum MovementPattern: String, Codable, CaseIterable, Hashable, Sendable {
    case push
    case pull
    case squat
    case hinge
    case lunge
    case core
    case locomotion
    case conditioning
    case mobility
}

/// How a set of this exercise is measured.
enum ExerciseMetric: String, Codable, Hashable, Sendable {
    /// Count reps (push-ups, goblet squats).
    case reps
    /// Hold or move for a time (plank, run interval).
    case duration
}

struct Exercise: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let name: String
    /// SF Symbol name.
    let symbol: String
    let kind: ExerciseKind
    let pattern: MovementPattern
    /// Empty means bodyweight.
    let equipment: Set<Equipment>
    let metric: ExerciseMetric
    /// True when a load (weight) is logged with each set.
    let isWeighted: Bool
    /// Short how-to cues, one per line.
    let cues: [String]
    let defaultRestSeconds: Int

    var isBodyweight: Bool { equipment.isEmpty }

    /// True when everything this exercise needs is in `owned`.
    func isAvailable(with owned: Set<Equipment>) -> Bool {
        equipment.isSubset(of: Equipment.expanding(owned))
    }
}
