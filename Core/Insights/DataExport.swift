import Foundation

/// Everything Arizona Fit keeps, as JSON (complete) or CSV (one row per set, one row per workout).
enum DataExport {
    static func json(_ data: TrainingData) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(data)
    }

    /// date, workout, exercise, set, target, reps, weight, unit, seconds, rpe, skipped
    static func setsCSV(_ data: TrainingData, library: ExerciseLibrary = .bundled) -> String {
        var rows = [["date", "workout", "exercise", "set", "target", "reps", "weight", "unit", "seconds", "rpe", "skipped"]]
        let iso = ISO8601DateFormatter()
        for workout in data.workouts.sorted(by: { $0.date < $1.date }) {
            for set in workout.log {
                rows.append([
                    iso.string(from: set.startedAt),
                    workout.title,
                    library.exercise(id: set.exerciseID)?.name ?? set.exerciseID,
                    String(set.position.set + 1),
                    targetText(set.target),
                    set.result?.reps.map(String.init) ?? "",
                    set.result?.weight.map { number($0) } ?? "",
                    set.result?.weight == nil ? "" : (workout.replay?.units ?? workout.loggedWeightUnits ?? data.profile.units).weightUnit,
                    set.result?.durationSeconds.map(String.init) ?? "",
                    set.result?.rpe.map(String.init) ?? "",
                    set.skipped ? "yes" : "no",
                ])
            }
        }
        return csv(rows)
    }

    /// date, workout, minutes, sets, volume, avg HR, max HR
    static func workoutsCSV(_ data: TrainingData) -> String {
        var rows = [["date", "workout", "minutes", "sets", "volume", "avg_hr", "max_hr"]]
        let iso = ISO8601DateFormatter()
        for workout in data.workouts.sorted(by: { $0.date < $1.date }) {
            rows.append([
                iso.string(from: workout.date), workout.title, number(workout.minutes),
                String(workout.summary.completedSets), number(workout.summary.volume),
                workout.heartRate.map { number($0.average) } ?? "", workout.heartRate.map { number($0.max) } ?? "",
            ])
        }
        return csv(rows)
    }

    static func historyCSV(_ workouts: [TrainingHistory.Row]) -> String {
        var rows = [["id", "date", "workout", "activity", "source", "minutes", "sets", "distance_meters", "completion", "record", "exercises"]]
        let iso = ISO8601DateFormatter()
        for row in workouts {
            let sets: String
            let distance: String
            switch row.entry {
            case .app(let workout):
                sets = String(workout.summary.completedSets)
                distance = ""
            case .health(let workout):
                sets = ""
                distance = workout.distanceMeters.map(number) ?? ""
            }
            rows.append([row.id.uuidString, iso.string(from: row.entry.date), row.title, row.activity, row.source.title,
                         number(row.entry.minutes), sets, distance, row.completion.rawValue, row.isRecord ? "yes" : "no",
                         row.exercises.joined(separator: "; ")])
        }
        return csv(rows)
    }

    static func csv(_ rows: [[String]]) -> String {
        rows.map { $0.map(escape).joined(separator: ",") }.joined(separator: "\n") + "\n"
    }

    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func number(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.2f", value)
    }

    private static func targetText(_ target: SetTarget) -> String {
        switch target {
        case .reps(let n): return "\(n) reps"
        case .duration(let s): return "\(s) s"
        case .maxReps: return "max reps"
        case .maxDuration: return "max time"
        case .repsInTime(let s): return "reps in \(s) s"
        }
    }
}
