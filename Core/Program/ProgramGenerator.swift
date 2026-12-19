import Foundation

/// Builds 4-week blocks (Foundations → Build → Peak) from benchmark + equipment + daily goal.
/// Deterministic: the same inputs always give the same program (IDs aside).
struct ProgramGenerator: Sendable {
    var library: ExerciseLibrary = .bundled

    static let weeks = 4
    /// Weeks 1–3 build, week 4 deloads and ends with a re-test.
    static let weekLoad: [Double] = [1.0, 1.1, 1.2, 0.8]

    func foundations(_ inputs: ProgramInputs) -> Program {
        program(.foundations, inputs)
    }

    func program(_ level: ProgramLevel, _ inputs: ProgramInputs) -> Program {
        let days = min(max(inputs.daysPerWeek, 3), 6)
        let goal = max(inputs.dailyGoalMinutes, 15)
        let levels = inputs.benchmark.levels

        let weeks: [ProgramWeek] = (1...Self.weeks).map { number in
            let load = Self.weekLoad[number - 1]
            let deload = number == Self.weeks
            var sessions: [ProgramSession] = []
            for kind in Self.schedule(days: days) {
                let plan: WorkoutPlan
                switch kind {
                case .strengthA, .strengthB:
                    plan = strengthSession(kind, programLevel: level, week: number, load: load, deload: deload,
                                           inputs: inputs, levels: levels, goalMinutes: goal)
                case .cardio:
                    plan = cardioSession(week: number, load: load,
                                         level: min((levels[.cardioBase] ?? 1) + Self.cardioBump(level), 5),
                                         goalMinutes: goal)
                case .easy:
                    plan = easySession(goalMinutes: goal)
                case .benchmark:
                    plan = FitnessBenchmark.plan()
                case .hiit:
                    plan = HIITClass.make(focus: .totalBody, minutes: goal, equipment: inputs.equipment, seed: number)
                case .zoneTwo:
                    plan = ZoneTwo.make(exerciseID: ExerciseLibrary.ID.briskWalk, minutes: goal)
                }
                sessions.append(ProgramSession(kind: kind, plan: plan))
            }
            if deload {
                // Last session of the block is the re-test.
                sessions[sessions.count - 1] = ProgramSession(kind: .benchmark, plan: FitnessBenchmark.plan())
            }
            return ProgramWeek(number: number, isDeload: deload, sessions: sessions)
        }
        return Program(title: level.title, weeks: weeks, level: level)
    }

    /// Build and Peak start cardio as if the benchmark were one / two levels higher.
    static func cardioBump(_ level: ProgramLevel) -> Int {
        switch level {
        case .foundations: return 0
        case .build: return 1
        case .peak: return 2
        }
    }

    /// Working sets per exercise by block and week (deload weeks always 2).
    static func sets(_ level: ProgramLevel, week: Int, deload: Bool) -> Int {
        if deload { return 2 }
        switch level {
        case .foundations: return week == 1 ? 2 : 3
        case .build: return week == 3 ? 4 : 3
        case .peak: return 4
        }
    }

    /// Alternate strength and cardio; extra days become easy days.
    static func schedule(days: Int) -> [SessionKind] {
        switch days {
        case ...3: return [.strengthA, .cardio, .strengthB]
        case 4: return [.strengthA, .cardio, .strengthB, .cardio]
        case 5: return [.strengthA, .cardio, .strengthB, .easy, .cardio]
        default: return [.strengthA, .cardio, .strengthB, .easy, .cardio, .easy]
        }
    }

    // MARK: Strength

    private func strengthSession(
        _ kind: SessionKind, programLevel: ProgramLevel, week: Int, load: Double, deload: Bool,
        inputs: ProgramInputs, levels: [FitnessArea: Int], goalMinutes: Int
    ) -> WorkoutPlan {
        // A gym has dumbbells, benches and bars too.
        let gym = inputs.equipment.contains(.gym)
        let owned = gym ? inputs.equipment.union([.dumbbells, .bench, .pullUpBar]) : inputs.equipment
        let dumbbells = owned.contains(.dumbbells)
        let push = levels[.pushStrength] ?? 1
        let core = levels[.coreEndurance] ?? 1
        let legs = levels[.legStrength] ?? 1
        let sets = Self.sets(programLevel, week: week, deload: deload)
        let repBump = programLevel == .build ? 2 : 0

        var main: [PlannedBlock] = []
        func add(_ id: String, reps: Int) {
            guard let exercise = library.exercise(id: id), exercise.isAvailable(with: owned) else { return }
            // Peak goes heavier on loaded lifts (fewer reps, more weight); bodyweight work keeps volume.
            let base = programLevel == .peak && exercise.isWeighted ? max(reps - 4, 5) : reps + repBump
            let target = scaledReps(base, load: load)
            main.append(.straightSets(id, count: sets, target: .reps(target),
                                      recovery: .rest(exercise.defaultRestSeconds)))
        }
        func addHold(_ id: String, seconds: Int) {
            guard let exercise = library.exercise(id: id) else { return }
            let hold = min(max(Int((Double(seconds) * load).rounded()), 15), 120)
            main.append(.straightSets(id, count: sets, target: .duration(seconds: hold),
                                      recovery: .rest(exercise.defaultRestSeconds)))
        }

        let pushID = push <= 2 ? "incline-push-up" : ExerciseLibrary.ID.pushUp
        let pushReps = pushUpReps(benchmark: inputs.benchmark.pushUps, level: push)
        let plankHold = plankSeconds(benchmark: inputs.benchmark.plankSeconds, level: core)

        switch kind {
        case .strengthA:
            add(gym ? "barbell-back-squat" : dumbbells ? "goblet-squat" : ExerciseLibrary.ID.airSquat, reps: repsForLevel(legs))
            if gym { add("barbell-bench-press", reps: repsForLevel(push)) } else { add(pushID, reps: pushReps) }
            add(gym ? "seated-cable-row" : "db-row", reps: repsForLevel(push))
            addHold(ExerciseLibrary.ID.plank, seconds: plankHold)
        default:
            add(gym ? "barbell-deadlift" : dumbbells ? "db-rdl" : "glute-bridge", reps: repsForLevel(legs))
            if gym {
                add("lat-pulldown", reps: repsForLevel(push))
                add("leg-press", reps: repsForLevel(legs))
            } else {
                add(dumbbells ? "db-floor-press" : pushID, reps: dumbbells ? repsForLevel(push) : pushReps)
                add(dumbbells ? "db-split-squat" : "reverse-lunge", reps: repsForLevel(legs))
            }
            if dumbbells { add("db-shoulder-press", reps: repsForLevel(push)) }
            add("dead-bug", reps: repsForLevel(core))
        }

        let warmUp = [
            PlannedBlock("jumping-jacks", section: .warmUp, sets: [PlannedSet(.duration(seconds: 60), recovery: .rest(15))]),
            PlannedBlock("worlds-greatest-stretch", section: .warmUp, sets: [PlannedSet(.duration(seconds: 60))]),
        ]
        let coolDown = [
            PlannedBlock("hip-flexor-stretch", section: .coolDown, sets: [PlannedSet(.duration(seconds: 60))]),
        ]
        var plan = WorkoutPlan(title: "\(kind.title) · Week \(week)", blocks: warmUp + main + coolDown)
        fit(&plan, minutes: goalMinutes)
        return plan
    }

    func repsForLevel(_ level: Int) -> Int {
        [8, 10, 12, 12, 15][min(max(level, 1), 5) - 1]
    }

    /// ~60% of the benchmark max, within 3…20; falls back to the level table.
    func pushUpReps(benchmark: Int?, level: Int) -> Int {
        guard let best = benchmark, level > 2 else { return repsForLevel(level) }
        return min(max(Int((Double(best) * 0.6).rounded()), 3), 20)
    }

    /// ~60% of the benchmark hold; falls back to 20 s.
    func plankSeconds(benchmark: Int?, level: Int) -> Int {
        guard let seconds = benchmark else { return 20 }
        return Int((Double(seconds) * 0.6).rounded())
    }

    private func scaledReps(_ reps: Int, load: Double) -> Int {
        max(Int((Double(reps) * load).rounded()), 3)
    }

    // MARK: Cardio

    /// Run/walk intervals sized to the goal: walk warm-up and cool-down around repeats.
    private func cardioSession(week: Int, load: Double, level: Int, goalMinutes: Int) -> WorkoutPlan {
        let warm = 5 * 60
        let cool = 5 * 60
        let budget = max(goalMinutes * 60 - warm - cool, 5 * 60)
        var blocks = [PlannedBlock(ExerciseLibrary.ID.briskWalk, section: .warmUp, sets: [PlannedSet(.duration(seconds: warm))])]

        if level >= 4 {
            let run = min(Int(Double(budget) * min(load, 1.0)), budget)
            blocks.append(PlannedBlock(ExerciseLibrary.ID.easyRun, sets: [PlannedSet(.duration(seconds: run))]))
        } else {
            // Run seconds per repeat grow with level and week; walk recovery shrinks.
            let baseRun: Double = [30, 60, 180][level - 1]
            let walk: Int = [120, 90, 60][level - 1]
            let run = Int((baseRun * load / 15).rounded()) * 15
            let repeats = max(budget / (run + walk), 1)
            blocks.append(.straightSets(ExerciseLibrary.ID.easyRun, count: repeats,
                                        target: .duration(seconds: run), recovery: .walk(walk)))
        }
        blocks.append(PlannedBlock(ExerciseLibrary.ID.briskWalk, section: .coolDown, sets: [PlannedSet(.duration(seconds: cool))]))
        return WorkoutPlan(title: "Run / walk · Week \(week)", blocks: blocks)
    }

    private func easySession(goalMinutes: Int) -> WorkoutPlan {
        let mobility = 3 * 60
        let walk = max(goalMinutes * 60 - mobility, 10 * 60)
        return WorkoutPlan(title: "Easy walk + mobility", blocks: [
            PlannedBlock(ExerciseLibrary.ID.briskWalk, sets: [PlannedSet(.duration(seconds: walk))]),
            PlannedBlock("cat-cow", section: .coolDown, sets: [PlannedSet(.duration(seconds: 60))]),
            PlannedBlock("worlds-greatest-stretch", section: .coolDown, sets: [PlannedSet(.duration(seconds: 60))]),
            PlannedBlock("hip-flexor-stretch", section: .coolDown, sets: [PlannedSet(.duration(seconds: 60))]),
        ])
    }

    // MARK: Fitting to the daily goal

    /// Drops one set at a time from the largest main blocks (never below 1) until the plan fits.
    private func fit(_ plan: inout WorkoutPlan, minutes: Int) {
        let limit = TimeInterval(minutes * 60)
        while WorkoutEstimate.seconds(for: plan) > limit {
            let candidates = plan.blocks.indices.filter { plan.blocks[$0].section == .main && plan.blocks[$0].sets.count > 1 }
            guard let index = candidates.max(by: { plan.blocks[$0].sets.count < plan.blocks[$1].sets.count }) else { return }
            plan.blocks[index].sets.removeLast()
        }
    }
}

/// Rough session length for planning (not for timing a live workout).
enum WorkoutEstimate {
    static let secondsPerRep: TimeInterval = 3
    static let openEndedSetSeconds: TimeInterval = 60

    static func seconds(for plan: WorkoutPlan) -> TimeInterval {
        // An AMRAP lasts exactly as long as its time cap.
        if let cap = plan.interval?.capSeconds { return TimeInterval(cap) }
        var total: TimeInterval = 0
        for (blockIndex, block) in plan.blocks.enumerated() {
            for (setIndex, set) in block.sets.enumerated() {
                // An EMOM set and its rest fill a fixed window.
                if let window = set.windowSeconds {
                    total += TimeInterval(window)
                    continue
                }
                switch set.target {
                case .reps(let reps): total += TimeInterval(reps) * secondsPerRep
                case .duration(let seconds), .repsInTime(let seconds): total += TimeInterval(seconds)
                case .maxReps, .maxDuration: total += openEndedSetSeconds
                }
                let isLast = blockIndex == plan.blocks.count - 1 && setIndex == block.sets.count - 1
                if !isLast { total += TimeInterval(set.recovery.seconds) }
            }
        }
        return total
    }
}
