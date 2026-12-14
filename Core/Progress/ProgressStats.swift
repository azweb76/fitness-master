import Foundation

/// Heart-rate zones as % of max HR (220 − age): Z1 < 60, Z2 60–70, Z3 70–80, Z4 80–90, Z5 ≥ 90.
enum HeartRateZones {
    static func maxHeartRate(age: Int) -> Double { Double(220 - age) }

    static func zone(averageHeartRate: Double, maxHeartRate: Double) -> Int {
        guard maxHeartRate > 0 else { return 1 }
        let percent = averageHeartRate / maxHeartRate
        switch percent {
        case ..<0.6: return 1
        case ..<0.7: return 2
        case ..<0.8: return 3
        case ..<0.9: return 4
        default: return 5
        }
    }

    static func title(_ zone: Int) -> String {
        ["Easy", "Light", "Moderate", "Hard", "Max"][min(max(zone, 1), 5) - 1]
    }
}

struct ProgressStats: Sendable {
    let log: TrainingLog
    var library: ExerciseLibrary = .bundled

    struct PatternSets: Hashable, Identifiable, Sendable {
        var pattern: MovementPattern
        var sets: Int
        var id: MovementPattern { pattern }
    }

    /// Completed sets per movement pattern in the last `days` days (FitnessMaster workouts).
    func setsByPattern(days: Int, now: Date) -> [PatternSets] {
        let cutoff = now.addingTimeInterval(-TimeInterval(days) * 86_400)
        var counts: [MovementPattern: Int] = [:]
        for workout in log.workouts where workout.date >= cutoff {
            for set in workout.log where !set.skipped {
                guard let pattern = library.exercise(id: set.exerciseID)?.pattern else { continue }
                counts[pattern, default: 0] += 1
            }
        }
        return MovementPattern.allCases.compactMap { pattern in
            counts[pattern].map { PatternSets(pattern: pattern, sets: $0) }
        }
    }

    struct PacePoint: Hashable, Identifiable, Sendable {
        var date: Date
        var secondsPerKm: Double
        var id: Date { date }
    }

    /// Run pace over time (Apple Health runs with distance), oldest first.
    func runPaces(days: Int, now: Date) -> [PacePoint] {
        let cutoff = now.addingTimeInterval(-TimeInterval(days) * 86_400)
        return log.external
            .filter { $0.startDate >= cutoff }
            .compactMap { workout in workout.paceSecondsPerKm.map { PacePoint(date: workout.startDate, secondsPerKm: $0) } }
            .sorted { $0.date < $1.date }
    }

    /// Workouts per heart-rate zone in the last `days` days. Empty without a max HR or HR data.
    func zoneCounts(days: Int, now: Date, maxHeartRate: Double?) -> [Int: Int] {
        guard let maxHR = maxHeartRate else { return [:] }
        let cutoff = now.addingTimeInterval(-TimeInterval(days) * 86_400)
        var counts: [Int: Int] = [:]
        for workout in log.external where workout.startDate >= cutoff {
            guard let average = workout.averageHeartRate else { continue }
            counts[HeartRateZones.zone(averageHeartRate: average, maxHeartRate: maxHR), default: 0] += 1
        }
        return counts
    }

    /// "5:42 /km" or "9:10 /mi".
    static func pace(_ secondsPerKm: Double, units: UnitSystem) -> String {
        let seconds = units == .imperial ? secondsPerKm * UnitSystem.metersPerMile / 1000 : secondsPerKm
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d /%@", total / 60, total % 60, units.distanceUnit)
    }
}

extension MovementPattern {
    var title: String {
        switch self {
        case .push: return "Push"
        case .pull: return "Pull"
        case .squat: return "Squat"
        case .hinge: return "Hinge"
        case .lunge: return "Lunge"
        case .core: return "Core"
        case .locomotion: return "Run / walk"
        case .conditioning: return "Conditioning"
        case .mobility: return "Mobility"
        }
    }
}
