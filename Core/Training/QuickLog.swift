import Foundation

/// Builds a saved workout from a one-line log ("20 push-ups", "plank 90 s") — used by Siri.
enum QuickLog {
    /// Rough seconds per rep when nothing else is known.
    static let secondsPerRep: TimeInterval = 3
    static let restBetweenSets: TimeInterval = 60

    static func workout(exercise: Exercise, sets: Int, reps: Int?, seconds: Int?, weight: Double?,
                        endingAt end: Date) -> CompletedWorkout {
        let sets = max(sets, 1)
        let target: SetTarget = exercise.metric == .duration ? .duration(seconds: max(seconds ?? 60, 1)) : .reps(max(reps ?? 10, 1))
        let workSeconds: TimeInterval
        switch target {
        case .duration(let s): workSeconds = TimeInterval(s)
        case .reps(let r): workSeconds = TimeInterval(r) * secondsPerRep
        default: workSeconds = 60
        }
        let total = max(workSeconds * Double(sets) + restBetweenSets * Double(sets - 1), 60)
        let start = end.addingTimeInterval(-total)

        var logged: [LoggedSet] = []
        var cursor = start
        for index in 0..<sets {
            let setEnd = cursor.addingTimeInterval(workSeconds)
            var result = SetResult()
            switch target {
            case .duration(let s): result.durationSeconds = s
            case .reps(let r): result.reps = r
            default: break
            }
            if exercise.isWeighted { result.weight = weight }
            logged.append(LoggedSet(position: WorkoutPosition(block: 0, set: index), exerciseID: exercise.id,
                                    target: target, result: result, skipped: false, startedAt: cursor, endedAt: setEnd))
            cursor = setEnd.addingTimeInterval(restBetweenSets)
        }
        let volume = exercise.isWeighted ? Double((reps ?? 0) * sets) * (weight ?? 0) : 0
        let summary = WorkoutSummary(startedAt: start, endedAt: end, activeSeconds: Int(total.rounded()),
                                     completedSets: sets, skippedSets: 0, volume: volume, endedEarly: false)
        return CompletedWorkout(kind: nil, title: title(exercise: exercise, sets: sets, target: target),
                                summary: summary, log: logged)
    }

    /// "20 Push-ups", "3 × 10 Goblet squat", "Plank 1:30".
    static func title(exercise: Exercise, sets: Int, target: SetTarget) -> String {
        switch target {
        case .duration(let s):
            let clock = String(format: "%d:%02d", s / 60, s % 60)
            return sets > 1 ? "\(exercise.name) \(sets) × \(clock)" : "\(exercise.name) \(clock)"
        case .reps(let r):
            return sets > 1 ? "\(sets) × \(r) \(exercise.name)" : "\(r) \(exercise.name)"
        default:
            return exercise.name
        }
    }
}

/// Matches spoken / typed names ("pushups", "squats", "jog") to library exercises.
enum ExerciseMatcher {
    static let aliases: [String: [String]] = [
        ExerciseLibrary.ID.pushUp: ["pushup", "pressup"],
        ExerciseLibrary.ID.airSquat: ["squat", "airsquat"],
        ExerciseLibrary.ID.briskWalk: ["walk", "walking"],
        ExerciseLibrary.ID.easyRun: ["run", "running", "jog", "jogging"],
        "reverse-lunge": ["lunge"],
        "db-row": ["row", "dumbbellrow"],
        "jumping-jacks": ["jumpingjack", "starjump"],
        "barbell-bench-press": ["bench"],
        "rowing-machine": ["rower", "indoorrow"],
        "stationary-bike": ["spinbike", "exercisebike"],
        "air-bike": ["fanbike"],
        "ski-trainer": ["skierg"],
        RogueEchoMachine.bike.exerciseID: ["rogueechobike", "rogueechoairbike", "echobike"],
        RogueEchoMachine.rower.exerciseID: ["rogueechorower"],
        RogueEchoMachine.ski.exerciseID: ["rogueechoski", "rogueechoskitrainer", "echoski"],
    ]

    static func normalize(_ text: String) -> String {
        let lowered = text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        var result = String(lowered.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
        // "pushups" → "pushup", "squats" → "squat"
        if result.count > 3, result.hasSuffix("es"), !result.hasSuffix("ses") { result.removeLast(2) }
        else if result.count > 3, result.hasSuffix("s") { result.removeLast() }
        return result
    }

    /// Best matches first: exact name or alias, then contains.
    static func matches(_ query: String, in library: ExerciseLibrary = .bundled) -> [Exercise] {
        let q = normalize(query)
        guard !q.isEmpty else { return [] }
        func terms(_ exercise: Exercise) -> [String] {
            [exercise.name, exercise.id].map(normalize)
                + (aliases[exercise.id] ?? []).map(normalize)
        }
        let exact = library.exercises.filter { terms($0).contains(q) }
        let partial = library.exercises.filter { exercise in
            !exact.contains(exercise) && terms(exercise).contains { $0.contains(q) || q.contains($0) }
        }
        return exact + partial
    }
}
