import Foundation

/// Something the spoken coach says. The app turns each cue into words in the person's language.
enum CoachCue: Hashable, Sendable {
    /// A class station begins ("Cardio 1", "Floor 2", "Finisher").
    case station(String)
    /// A set begins: the exercise, which set, and what it asks for.
    case startSet(exerciseID: String, set: Int, of: Int, target: SetTarget, weight: Double?)
    /// A rest (or walk) begins, with what comes next.
    case rest(seconds: Int, kind: Recovery.Kind, nextExerciseID: String)
    /// Seconds left on a timed set or rest: 10, then 3, 2, 1.
    case countdown(Int)
    /// Half of a long timed set is done.
    case halfway
    /// Reps left in the set, from the watch's count: 3, 2, 1.
    case repsLeft(Int)
    case water
    /// Heart rate drifted out of the target zone, or came back.
    case zone(ZoneNudge)
    case finished(minutes: Int, sets: Int)
}

enum CoachDetail: String, CaseIterable {
    case minimal, standard, detailed

    func includes(_ cue: CoachCue) -> Bool {
        switch (self, cue) {
        case (.minimal, .halfway), (.minimal, .repsLeft), (.minimal, .station):
            return false
        default:
            return true
        }
    }
}

enum CoachCountdown: String, CaseIterable {
    case off, finalSeconds, tenAndFinal

    func includes(_ seconds: Int) -> Bool {
        switch self {
        case .off: return false
        case .finalSeconds: return (1...3).contains(seconds)
        case .tenAndFinal: return seconds == 10 || (1...3).contains(seconds)
        }
    }
}

/// Works out what the coach should say as a workout moves on. Call `cues` on every tick;
/// each cue comes once. Pure, so it can be tested without speech.
struct CoachTracker: Sendable {
    private var phaseKey: String?
    /// How long the current timed set or rest was when it began, in seconds.
    private var phaseLength = 0
    private var spokenCountdowns: Set<Int> = []
    private var spokeHalfway = false
    private var spokenRepsLeft: Set<Int> = []

    /// Timed sets and rests at least this long get "10 seconds".
    static let tenSecondWarningMin = 20
    /// Timed sets at least this long get "halfway".
    static let halfwayMin = 60

    init() {}

    mutating func cues(engine: WorkoutEngine, now: Date, countedReps: Int? = nil) -> [CoachCue] {
        let key = Self.key(engine)
        var cues: [CoachCue] = []
        if key != phaseKey {
            phaseKey = key
            spokenCountdowns = []
            spokeHalfway = false
            spokenRepsLeft = []
            phaseLength = Int((engine.remainingSeconds(at: now) ?? 0).rounded(.up))
            if let station = Self.newStation(engine) { cues.append(.station(station)) }
            if let opening = Self.opening(engine, now: now) { cues.append(opening) }
        }
        guard !engine.isPaused else { return cues }
        switch engine.phase {
        case .working(let position, _):
            let planned = engine.plan.blocks[position.block].sets[position.set]
            if let limit = planned.target.timeLimitSeconds, let remaining = engine.remainingSeconds(at: now) {
                if limit >= Self.halfwayMin, !spokeHalfway, remaining <= Double(limit) / 2, remaining > 10 {
                    spokeHalfway = true
                    cues.append(.halfway)
                }
                cues += countdown(remaining: remaining)
            }
            if case .reps(let target) = planned.target, let counted = countedReps, counted > 0 {
                let left = target - counted
                if (1...3).contains(left), !spokenRepsLeft.contains(left) {
                    spokenRepsLeft.insert(left)
                    cues.append(.repsLeft(left))
                }
            }
        case .resting:
            if let remaining = engine.remainingSeconds(at: now) {
                cues += countdown(remaining: remaining)
            }
        case .notStarted, .finished:
            break
        }
        return cues
    }

    /// "10 seconds" once (long enough sets and rests), then 3, 2, 1.
    private mutating func countdown(remaining: TimeInterval) -> [CoachCue] {
        let left = Int(remaining.rounded(.up))
        var cues: [CoachCue] = []
        if left <= 10, left > 3, !spokenCountdowns.contains(10) {
            spokenCountdowns.insert(10)
            // Only worth saying when the set or rest started well above ten seconds.
            if phaseLength >= Self.tenSecondWarningMin { cues.append(.countdown(10)) }
        }
        if (1...3).contains(left), !spokenCountdowns.contains(left) {
            spokenCountdowns.formUnion(left...3)
            cues.append(.countdown(left))
        }
        return cues
    }

    /// Changes when a new set, rest or the finish begins, and not on pause or resume.
    private static func key(_ engine: WorkoutEngine) -> String {
        let done = engine.finishedSetCount
        switch engine.phase {
        case .notStarted: return "idle"
        case .working(let position, _): return "set-\(position.block)-\(position.set)-\(done)"
        case .resting(let next, _, _): return "rest-\(next.block)-\(next.set)-\(done)"
        case .finished: return "done"
        }
    }

    /// The station's name when this set starts a new one.
    private static func newStation(_ engine: WorkoutEngine) -> String? {
        guard case .working(let position, _) = engine.phase, let label = engine.plan.blocks[position.block].label else { return nil }
        let previous = engine.log.last.flatMap { engine.plan.blocks[$0.position.block].label }
        return previous == label ? nil : label
    }

    private static func opening(_ engine: WorkoutEngine, now: Date) -> CoachCue? {
        switch engine.phase {
        case .notStarted:
            return nil
        case .working(let position, _):
            let block = engine.plan.blocks[position.block]
            let planned = block.sets[position.set]
            // Interval workouts have their own rounds and minutes on screen: "set 3 of 20" would mislead.
            return .startSet(exerciseID: block.exerciseID, set: position.set + 1,
                             of: engine.plan.interval == nil ? block.sets.count : 1,
                             target: planned.target, weight: planned.weight)
        case .resting(let next, let until, let kind):
            return .rest(seconds: Int(max(0, until.timeIntervalSince(now)).rounded()), kind: kind,
                         nextExerciseID: engine.plan.blocks[next.block].exerciseID)
        case .finished(let summary):
            return .finished(minutes: Int((Double(summary.activeSeconds) / 60).rounded()), sets: summary.completedSets)
        }
    }
}
