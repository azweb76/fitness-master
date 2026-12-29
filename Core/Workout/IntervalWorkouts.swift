import Foundation

/// What makes a plan an interval workout.
struct IntervalSpec: Codable, Hashable, Sendable {
    enum Format: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
        /// Every minute on the minute: do the reps at the start of each minute, rest for what's left of it.
        case emom
        /// As many rounds as possible of a short circuit before the time runs out.
        case amrap
        /// Short all-out bursts with shorter rests: classically 8 × 20 s on, 10 s off.
        case tabata

        var id: String { rawValue }

        var title: String {
            switch self {
            case .emom: return "EMOM"
            case .amrap: return "AMRAP"
            case .tabata: return "Tabata"
            }
        }

        var subtitle: String {
            switch self {
            case .emom: return "Every minute on the minute"
            case .amrap: return "As many rounds as possible"
            case .tabata: return "20 seconds on, 10 off"
            }
        }

        var symbol: String {
            switch self {
            case .emom: return "clock.arrow.circlepath"
            case .amrap: return "arrow.triangle.2.circlepath"
            case .tabata: return "bolt.heart"
            }
        }
    }

    var format: Format
    /// AMRAP: the workout ends when this much workout time has passed.
    var capSeconds: Int?
    /// Exercise slots in one cycle. Older saved plans can infer this from their set order.
    var roundSize: Int?
}

/// One exercise in an interval workout, with its reps or seconds.
struct IntervalMove: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    var exerciseID: String
    /// Reps for rep exercises; nil for timed ones.
    var reps: Int?
    /// Seconds for timed exercises (holds, cardio) in an EMOM or AMRAP.
    var seconds: Int?

    init(_ exerciseID: String, reps: Int? = nil, seconds: Int? = nil) {
        self.exerciseID = exerciseID
        self.reps = reps
        self.seconds = seconds
    }

    var target: SetTarget {
        if let reps { return .reps(max(reps, 1)) }
        return .duration(seconds: max(seconds ?? 30, 5))
    }
}

/// Builds EMOM, AMRAP and Tabata workouts for the workout engine.
enum IntervalWorkouts {
    static let minuteRange = 4...45
    static let tabataRoundRange = 4...16

    /// Every minute on the minute for `minutes` minutes. Several exercises take turns, one per minute.
    static func emom(_ moves: [IntervalMove], minutes: Int) -> WorkoutPlan {
        let moves = moves.isEmpty ? [IntervalMove(ExerciseLibrary.ID.pushUp, reps: 10)] : moves
        let minutes = minutes.clamped(to: minuteRange)
        func set(_ move: IntervalMove) -> PlannedSet {
            var target = move.target
            // A timed exercise has to leave some of the minute to rest.
            if case .duration(let seconds) = target { target = .duration(seconds: min(seconds, 50)) }
            var planned = PlannedSet(target, recovery: .none)
            planned.windowSeconds = 60
            return planned
        }
        let blocks: [PlannedBlock]
        if moves.count == 1 {
            blocks = [PlannedBlock(moves[0].exerciseID, sets: Array(repeating: set(moves[0]), count: minutes))]
        } else {
            blocks = (0..<minutes).map { minute in
                let move = moves[minute % moves.count]
                return PlannedBlock(move.exerciseID, sets: [set(move)])
            }
        }
        return WorkoutPlan(title: "EMOM · \(minutes) min", blocks: blocks, interval: IntervalSpec(format: .emom, roundSize: moves.count))
    }

    /// As many rounds as possible of the circuit in `minutes`. The exercises run back to back with no rest.
    static func amrap(_ moves: [IntervalMove], minutes: Int) -> WorkoutPlan {
        let moves = moves.isEmpty ? [IntervalMove(ExerciseLibrary.ID.airSquat, reps: 15)] : moves
        let minutes = minutes.clamped(to: minuteRange)
        let roundSeconds = moves.reduce(0.0) { total, move in
            switch move.target {
            case .reps(let reps): return total + Double(reps) * WorkoutEstimate.secondsPerRep
            case .duration(let seconds): return total + Double(seconds)
            default: return total + WorkoutEstimate.openEndedSetSeconds
            }
        }
        // Far more rounds than anyone finishes: the time cap ends it.
        let rounds = (Int(Double(minutes * 60) / max(roundSeconds, 10)) * 2 + 5).clamped(to: 20...150)
        let blocks = moves.map { move -> PlannedBlock in
            var block = PlannedBlock(move.exerciseID, sets: Array(repeating: PlannedSet(move.target, recovery: .none), count: rounds))
            if moves.count > 1 { block.supersetGroup = 1 }
            return block
        }
        return WorkoutPlan(title: "AMRAP · \(minutes) min", blocks: blocks,
                           interval: IntervalSpec(format: .amrap, capSeconds: minutes * 60, roundSize: moves.count))
    }

    /// `rounds` bursts of `work` seconds with `rest` seconds between. Several exercises take turns.
    static func tabata(_ exerciseIDs: [String], rounds: Int = 8, work: Int = 20, rest: Int = 10) -> WorkoutPlan {
        let ids = exerciseIDs.isEmpty ? ["high-knees"] : exerciseIDs
        let rounds = rounds.clamped(to: tabataRoundRange)
        func set(_ round: Int) -> PlannedSet {
            PlannedSet(.duration(seconds: max(work, 5)), recovery: round == rounds - 1 ? .none : .rest(max(rest, 0)))
        }
        let blocks: [PlannedBlock]
        if ids.count == 1 {
            blocks = [PlannedBlock(ids[0], sets: (0..<rounds).map(set))]
        } else {
            blocks = (0..<rounds).map { PlannedBlock(ids[$0 % ids.count], sets: [set($0)]) }
        }
        let seconds = rounds * (max(work, 5) + max(rest, 0)) - max(rest, 0)
        let minutes = max(1, Int((Double(seconds) / 60).rounded()))
        return WorkoutPlan(title: "Tabata · \(minutes) min", blocks: blocks, interval: IntervalSpec(format: .tabata, roundSize: ids.count))
    }

    /// Ready-made interval workouts for Train and the watch, using what the person owns.
    enum Preset: String, Codable, Hashable, Sendable {
        case strengthEMOM, circuitAMRAP, tabata, powerEMOM
    }

    static func presets(equipment: Set<Equipment>) -> [WorkoutPlan] {
        namedPresets(equipment: equipment).map(\.1)
    }

    static func namedPresets(equipment: Set<Equipment>) -> [(Preset, WorkoutPlan)] {
        let owned = equipment
        let squat = owned.contains(.dumbbells) ? IntervalMove("goblet-squat", reps: 10) : IntervalMove(ExerciseLibrary.ID.airSquat, reps: 15)
        let swing = owned.contains(.kettlebell) ? IntervalMove("kb-swing", reps: 15) : IntervalMove("glute-bridge", reps: 15)
        return [
            (.strengthEMOM, emom([IntervalMove(ExerciseLibrary.ID.pushUp, reps: 8), squat], minutes: 10)),
            (.circuitAMRAP, amrap([squat, IntervalMove(ExerciseLibrary.ID.pushUp, reps: 10), IntervalMove("reverse-lunge", reps: 10),
                   IntervalMove(ExerciseLibrary.ID.plank, seconds: 30)], minutes: 12)),
            (.tabata, tabata(["high-knees", "mountain-climbers"])),
            (.powerEMOM, emom([swing, IntervalMove("burpee", reps: 6)], minutes: 12)),
        ]
    }
}

/// Where an interval workout is: "Minute 3 of 10", "Round 3 of 8" or "Round 4".
enum IntervalProgress: Hashable, Sendable {
    case minute(Int, of: Int)
    case round(Int, of: Int)
    case openRound(Int)
}

extension WorkoutEngine {
    var intervalProgress: IntervalProgress? {
        guard let position = currentPosition else { return nil }
        if isInUnlimitedRounds { return .openRound(position.set + 1) }
        guard let format = plan.interval?.format else { return nil }
        let order = plan.setOrder
        let index = (order.firstIndex(of: position) ?? 0) + 1
        switch format {
        case .emom: return .minute(index, of: order.count)
        case .tabata: return .round(index, of: order.count)
        case .amrap:
            // Rounds finished = sets logged of the circuit's last exercise.
            let lastBlock = plan.blocks.count - 1
            return .openRound(log.filter { $0.position.block == lastBlock }.count + 1)
        }
    }

    /// AMRAP result: full rounds, plus exercises done in the unfinished one.
    var amrapResult: (rounds: Int, extra: Int)? {
        guard plan.interval?.format == .amrap, !plan.blocks.isEmpty else { return nil }
        let done = log.filter { !$0.skipped }.count
        let perRound = plan.blocks.count
        return (done / perRound, done % perRound)
    }
}
