import Foundation

/// Builds 4-week blocks (Foundations → Build → Peak) from benchmark + equipment + daily goal.
/// The same inputs and block ID produce the same program.
struct ProgramGenerator: Sendable {
    var library: ExerciseLibrary = .bundled

    static let weeks = 4
    /// Weeks 1–3 build, week 4 deloads and ends with a re-test.
    static let weekLoad: [Double] = [1.0, 1.1, 1.2, 0.8]

    func foundations(_ inputs: ProgramInputs, id: UUID = UUID()) -> Program {
        program(.foundations, inputs, id: id)
    }

    func program(_ level: ProgramLevel, _ inputs: ProgramInputs, id: UUID = UUID()) -> Program {
        let days = min(max(inputs.daysPerWeek, 3), 6)
        let goal = max(inputs.dailyGoalMinutes, 15)
        let levels = inputs.benchmark.levels
        var profile = TrainingProfile(equipment: inputs.equipment)
        profile.lowImpact = inputs.lowImpact
        profile.lowSpinalLoad = inputs.lowSpinalLoad

        let weeks: [ProgramWeek] = (1...Self.weeks).map { number in
            let load = Self.weekLoad[number - 1]
            let deload = number == Self.weeks
            let schedule = Self.schedule(days: days, goal: inputs.goal, week: number)
            let sessions = schedule.enumerated().map { index, scheduledKind in
                let kind = deload && index == days - 1 ? .benchmark : scheduledKind
                var plan: WorkoutPlan
                switch kind {
                case .strengthA, .strengthB:
                    plan = strengthSession(kind, programLevel: level, week: number, load: load, deload: deload,
                                           inputs: inputs, levels: levels, goalMinutes: goal)
                case .cardio:
                    let isFiveK = inputs.goal == .fiveK
                    let minutes = isFiveK && index != 0 ? max(15, goal * 4 / 5) : goal
                    plan = cardioSession(week: number, load: load, fiveK: isFiveK,
                                         level: min((levels[.cardioBase] ?? 1) + Self.cardioBump(level), 5),
                                         goalMinutes: minutes)
                case .easy:
                    switch inputs.goal {
                    case .mobility:
                        plan = mobilitySession(goalMinutes: goal, load: load)
                    case .returnToExercise:
                        let minutes = max(10, Int(Double(min(goal, 20)) * load * 0.75))
                        plan = easySession(goalMinutes: minutes, minimumWalkMinutes: 5)
                    default:
                        plan = easySession(goalMinutes: goal)
                    }
                case .benchmark:
                    plan = FitnessBenchmark.plan()
                case .hiit:
                    plan = HIITClass.trainingSession(minutes: goal, equipment: inputs.equipment, seed: number,
                                                     lowImpact: false, library: library)
                case .zoneTwo:
                    let exerciseID = (levels[.cardioBase] ?? 1) >= 4 ? ExerciseLibrary.ID.easyRun : ExerciseLibrary.ID.briskWalk
                    let minutes = max(15, Int(Double(goal) * min(load * 0.85, 1)))
                    plan = ZoneTwo.make(exerciseID: exerciseID, minutes: minutes, library: library, exactDuration: true)
                }
                if kind != .benchmark, inputs.lowImpact || inputs.lowSpinalLoad {
                    plan = WorkoutPreparation(plan, profile: profile, library: library).plan
                    if kind == .cardio && inputs.lowImpact {
                        plan.title = kind.suggestedTitle(lowImpact: true)
                    }
                }
                let slot = (number - 1) * 6 + index
                plan.id = Self.childID(of: id, offset: 2 * slot + 2)
                return ProgramSession(id: Self.childID(of: id, offset: 2 * slot + 1), kind: kind, plan: plan)
            }
            return ProgramWeek(number: number, isDeload: deload, sessions: sessions)
        }
        return Program(id: id, title: level.title, weeks: weeks, level: level, goal: inputs.goal)
    }

    /// Each of the 24 possible slots has its own pair of identifiers within a fresh block namespace.
    private static func childID(of blockID: UUID, offset: Int) -> UUID {
        var bytes = blockID.uuid
        bytes.15 ^= UInt8(offset)
        return UUID(uuid: bytes)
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

    private static func schedule(days: Int, goal: TrainingGoal, week: Int) -> [SessionKind] {
        let intervals = (2...3).contains(week)
        let sessions: [SessionKind]
        switch goal {
        case .generalFitness:
            guard intervals else { return schedule(days: days) }
            switch days {
            case 3: return [.strengthA, week == 2 ? .zoneTwo : .hiit, .strengthB]
            case 4: return [.strengthA, .hiit, .zoneTwo, .strengthB]
            case 5: return [.strengthA, .zoneTwo, .strengthB, .hiit, .easy]
            default: return [.strengthA, .zoneTwo, .hiit, .easy, .strengthB, .zoneTwo]
            }
        case .strength: sessions = [.strengthA, .zoneTwo, .strengthB, .easy, .strengthA, .easy]
        case .muscleGrowth: sessions = [.strengthA, .zoneTwo, .strengthB, .strengthA, .easy, .strengthB]
        case .endurance:
            sessions = [.zoneTwo, .strengthA, days == 3 && week == 3 ? .hiit : .zoneTwo,
                        intervals ? .hiit : .cardio, .easy, .zoneTwo]
        case .mobility: sessions = [.easy, .strengthA, .easy, .easy, .strengthB, .easy]
        case .returnToExercise: sessions = [.easy, .strengthA, .easy, .strengthB, .easy, .easy]
        case .fiveK: sessions = [.cardio, .strengthA, .cardio, .easy, .cardio, .easy]
        }
        return Array(sessions.prefix(days))
    }

    // MARK: Strength

    private func strengthSession(
        _ kind: SessionKind, programLevel: ProgramLevel, week: Int, load: Double, deload: Bool,
        inputs: ProgramInputs, levels: [FitnessArea: Int], goalMinutes: Int
    ) -> WorkoutPlan {
        let owned = inputs.equipment
        let dumbbells = owned.contains(.dumbbells)
        let push = levels[.pushStrength] ?? 1
        let core = levels[.coreEndurance] ?? 1
        let legs = levels[.legStrength] ?? 1
        let baseSets = Self.sets(programLevel, week: week, deload: deload)
        let sets: Int
        switch inputs.goal {
        case .muscleGrowth: sets = deload ? baseSets : baseSets + 1
        case .returnToExercise: sets = deload || week < 3 ? 1 : 2
        default: sets = baseSets
        }
        let repBump = programLevel == .build ? 2 : 0
        let returning = inputs.goal == .returnToExercise

        var main: [PlannedBlock] = []
        func available(_ id: String) -> Bool {
            library.exercise(id: id)?.isAvailable(with: owned) == true
        }
        func add(_ id: String, reps: Int) {
            guard let exercise = library.exercise(id: id), exercise.isAvailable(with: owned) else { return }
            // Peak goes heavier on loaded lifts (fewer reps, more weight); bodyweight work keeps volume.
            let base = programLevel == .peak && exercise.isWeighted ? max(reps - 4, 5) : reps + repBump
            let target: Int
            let rest: Int
            switch inputs.goal {
            case .strength:
                target = scaledReps(max(base - 3, 3), load: load)
                rest = exercise.defaultRestSeconds + 30
            case .muscleGrowth:
                target = scaledReps(max(base + 2, 10), load: load)
                rest = exercise.defaultRestSeconds
            case .returnToExercise:
                target = scaledReps(max(min(base / 2, 8), 3), load: load)
                rest = exercise.defaultRestSeconds + 15
            default:
                target = scaledReps(base, load: load)
                rest = exercise.defaultRestSeconds
            }
            main.append(.straightSets(id, count: sets, target: .reps(target),
                                      recovery: .rest(rest)))
        }
        func addHold(_ id: String, seconds: Int) {
            guard let exercise = library.exercise(id: id) else { return }
            let hold = min(max(Int((Double(seconds) * load).rounded()), 15), returning ? 20 : 120)
            main.append(.straightSets(id, count: sets, target: .duration(seconds: hold),
                                      recovery: .rest(exercise.defaultRestSeconds)))
        }

        let pushID = push <= 2 ? "incline-push-up" : ExerciseLibrary.ID.pushUp
        let pushReps = pushUpReps(benchmark: inputs.benchmark.pushUps, level: push)
        let plankHold = plankSeconds(benchmark: inputs.benchmark.plankSeconds, level: core)

        switch kind {
        case .strengthA:
            let squat = dumbbells ? "goblet-squat" : ExerciseLibrary.ID.airSquat
            add(available("barbell-back-squat") ? "barbell-back-squat" : squat, reps: repsForLevel(legs))
            if available("barbell-bench-press") { add("barbell-bench-press", reps: repsForLevel(push)) }
            else { add(pushID, reps: pushReps) }
            add(available("seated-cable-row") ? "seated-cable-row" : "db-row", reps: repsForLevel(push))
            addHold(ExerciseLibrary.ID.plank, seconds: plankHold)
        default:
            let hinge = dumbbells ? "db-rdl" : "glute-bridge"
            add(available("barbell-deadlift") ? "barbell-deadlift" : hinge, reps: repsForLevel(legs))
            if available("lat-pulldown") {
                add("lat-pulldown", reps: repsForLevel(push))
            } else {
                add(dumbbells ? "db-floor-press" : pushID, reps: dumbbells ? repsForLevel(push) : pushReps)
            }
            let lunge = dumbbells ? "db-split-squat" : "reverse-lunge"
            add(available("leg-press") ? "leg-press" : lunge, reps: repsForLevel(legs))
            if dumbbells { add("db-shoulder-press", reps: repsForLevel(push)) }
            add("dead-bug", reps: repsForLevel(core))
        }

        let warmUp = [
            PlannedBlock(returning ? ExerciseLibrary.ID.briskWalk : "jumping-jacks",
                         section: .warmUp, sets: [PlannedSet(.duration(seconds: 60), recovery: .rest(15))]),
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
    private func cardioSession(week: Int, load: Double, fiveK: Bool, level: Int, goalMinutes: Int) -> WorkoutPlan {
        let warm = 5 * 60
        let cool = 5 * 60
        let budget = max(goalMinutes * 60 - warm - cool, 5 * 60)
        var blocks = [PlannedBlock(ExerciseLibrary.ID.briskWalk, section: .warmUp, sets: [PlannedSet(.duration(seconds: warm))])]

        if level >= 4 {
            let run = min(Int(Double(budget) * min(fiveK ? load * 0.85 : load, 1)), budget)
            blocks.append(PlannedBlock(ExerciseLibrary.ID.easyRun, sets: [PlannedSet(.duration(seconds: run))]))
        } else {
            // Run seconds per repeat grow with level and week; walk recovery shrinks.
            let baseRun: Double = [30, 60, 180][level - 1]
            let walk: Int = [120, 90, 60][level - 1]
            let workBudget = fiveK && load < 1 ? Int(Double(budget) * load) : budget
            let scaledRun = Int((baseRun * load * (fiveK ? 1.15 : 1) / 15).rounded()) * 15
            let run = fiveK ? min(scaledRun, workBudget - walk) : scaledRun
            let repeats = max(workBudget / (run + walk), 1)
            blocks.append(.straightSets(ExerciseLibrary.ID.easyRun, count: repeats,
                                        target: .duration(seconds: run), recovery: .walk(walk)))
        }
        blocks.append(PlannedBlock(ExerciseLibrary.ID.briskWalk, section: .coolDown, sets: [PlannedSet(.duration(seconds: cool))]))
        return WorkoutPlan(title: "Run / walk · Week \(week)", blocks: blocks)
    }

    private func easySession(goalMinutes: Int, minimumWalkMinutes: Int = 10) -> WorkoutPlan {
        let mobility = 3 * 60
        let walk = max(goalMinutes * 60 - mobility, minimumWalkMinutes * 60)
        return WorkoutPlan(title: "Easy walk + mobility", blocks: [
            PlannedBlock(ExerciseLibrary.ID.briskWalk, sets: [PlannedSet(.duration(seconds: walk))]),
            PlannedBlock("cat-cow", section: .coolDown, sets: [PlannedSet(.duration(seconds: 60))]),
            PlannedBlock("worlds-greatest-stretch", section: .coolDown, sets: [PlannedSet(.duration(seconds: 60))]),
            PlannedBlock("hip-flexor-stretch", section: .coolDown, sets: [PlannedSet(.duration(seconds: 60))]),
        ])
    }

    private func mobilitySession(goalMinutes: Int, load: Double) -> WorkoutPlan {
        let rounds = load < 1 ? 1 : 2
        let seconds = min(Int(60 * load), (goalMinutes - 3) * 60 / (rounds * 4))
        let mobility = ["cat-cow", "worlds-greatest-stretch", "hip-flexor-stretch", "thread-the-needle"]
        return WorkoutPlan(title: String(localized: "Mobility"), blocks: [
            PlannedBlock(ExerciseLibrary.ID.briskWalk, section: .warmUp, sets: [PlannedSet(.duration(seconds: 180))]),
        ] + mobility.map {
            .straightSets($0, count: rounds, target: .duration(seconds: seconds), recovery: .none)
        })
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
        let order = plan.setOrder
        return order.enumerated().reduce(0) { total, item in
            let (index, position) = item
            let set = plan.blocks[position.block].sets[position.set]
            if let window = set.windowSeconds { return total + TimeInterval(window) }
            let next = index + 1
            let usesRecovery = next < order.count && !plan.isSupersetContinuation(from: position, to: order[next])
            return total + workSeconds(for: set.target) + (usesRecovery ? TimeInterval(set.recovery.seconds) : 0)
        }
    }

    static func workSeconds(for target: SetTarget) -> TimeInterval {
        switch target {
        case .reps(let reps): TimeInterval(reps) * secondsPerRep
        case .duration(let seconds), .repsInTime(let seconds): TimeInterval(seconds)
        case .maxReps, .maxDuration: openEndedSetSeconds
        }
    }
}
