import XCTest
@testable import ArizonaFit

final class ProgramGeneratorTests: XCTestCase {
    let generator = ProgramGenerator()
    let date = Date(timeIntervalSinceReferenceDate: 3_000_000)

    func beginner() -> BenchmarkResult {
        BenchmarkResult(date: date, pushUps: 3, plankSeconds: 25, squatsIn60: 18, runWalkMeters: 1400)
    }

    func fit() -> BenchmarkResult {
        BenchmarkResult(date: date, pushUps: 30, plankSeconds: 100, squatsIn60: 45, runWalkMeters: 2600)
    }

    func inputs(_ benchmark: BenchmarkResult, equipment: Set<Equipment> = [], goal: Int = 30, days: Int = 4) -> ProgramInputs {
        ProgramInputs(benchmark: benchmark, equipment: equipment, dailyGoalMinutes: goal, daysPerWeek: days)
    }

    func allPlans(_ program: Program) -> [WorkoutPlan] {
        program.weeks.flatMap { $0.sessions.map(\.plan) }
    }

    func testGenerationAppliesBothMovementPreferencesAndPreservesRetest() {
        var preferences = inputs(fit(), equipment: [.barbell, .barbellRack, .bench, .cableMachine, .legPress])
        let id = UUID()
        let original = generator.program(.peak, preferences, id: id)
        preferences.lowImpact = true
        preferences.lowSpinalLoad = true
        let adapted = generator.program(.peak, preferences, id: id)
        XCTAssertEqual(adapted, generator.program(.peak, preferences, id: id))
        XCTAssertEqual(allPlans(adapted).map(\.id), allPlans(original).map(\.id))
        XCTAssertEqual(adapted.weeks.last?.sessions.last, original.weeks.last?.sessions.last)
        let ids = adapted.weeks.flatMap(\.sessions).filter { $0.kind != .benchmark }
            .flatMap { $0.plan.blocks.map(\.exerciseID) }
        XCTAssertTrue(ids.contains("glute-bridge"))
        XCTAssertTrue(ids.contains(ExerciseLibrary.ID.briskWalk))
        XCTAssertFalse(ids.contains(where: LowImpact.isHighImpact))
        XCTAssertFalse(ids.contains(where: LowSpinalLoad.isHigherLoad))
    }

    func testFourWeeksWithDeloadAndRetest() {
        let program = generator.foundations(inputs(beginner()))
        XCTAssertEqual(program.title, "Foundations")
        XCTAssertEqual(program.weeks.map(\.number), [1, 2, 3, 4])
        XCTAssertEqual(program.weeks.map(\.isDeload), [false, false, false, true])
        XCTAssertEqual(program.weeks.last?.sessions.last?.kind, .benchmark)
        XCTAssertEqual(program.weeks[0].sessions.map(\.kind), [.strengthA, .cardio, .strengthB, .cardio])
    }

    func testDaysPerWeekIsClampedAndScheduled() {
        XCTAssertEqual(generator.foundations(inputs(beginner(), days: 1)).weeks[0].sessions.count, 3)
        XCTAssertEqual(generator.foundations(inputs(beginner(), days: 5)).weeks[0].sessions.map(\.kind),
                       [.strengthA, .cardio, .strengthB, .easy, .cardio])
        XCTAssertEqual(generator.foundations(inputs(beginner(), days: 9)).weeks[0].sessions.count, 6)
    }

    func testEveryExerciseExistsAndMatchesEquipment() {
        for equipment in [Set<Equipment>(), [.dumbbells]] {
            let program = generator.foundations(inputs(fit(), equipment: equipment, days: 6))
            for plan in allPlans(program) {
                for block in plan.blocks {
                    let exercise = ExerciseLibrary.bundled.exercise(id: block.exerciseID)
                    XCTAssertNotNil(exercise, block.exerciseID)
                    XCTAssertTrue(exercise?.isAvailable(with: equipment) ?? false, "\(block.exerciseID) needs gear")
                    XCTAssertFalse(block.sets.isEmpty, block.exerciseID)
                }
            }
        }
    }

    func testBodyweightOnlyHasNoDumbbellWork() {
        let program = generator.foundations(inputs(fit()))
        let ids = Set(allPlans(program).flatMap { $0.blocks.map(\.exerciseID) })
        XCTAssertFalse(ids.contains("goblet-squat"))
        XCTAssertFalse(ids.contains("db-row"))
        XCTAssertTrue(ids.contains(ExerciseLibrary.ID.airSquat))
    }

    func testDumbbellsAddLoadedPatterns() {
        let program = generator.foundations(inputs(fit(), equipment: [.dumbbells], goal: 60))
        let ids = Set(allPlans(program).flatMap { $0.blocks.map(\.exerciseID) })
        XCTAssertTrue(ids.isSuperset(of: ["goblet-squat", "db-row", "db-rdl", "db-floor-press", "db-split-squat", "db-shoulder-press"]))
    }

    func testBeginnerGetsInclinePushUpsAndShortRunIntervals() {
        let program = generator.foundations(inputs(beginner()))
        let strengthA = program.weeks[0].sessions[0].plan
        XCTAssertTrue(strengthA.blocks.contains { $0.exerciseID == "incline-push-up" })
        let cardio = program.weeks[0].sessions[1].plan
        let runs = cardio.blocks.first { $0.exerciseID == ExerciseLibrary.ID.easyRun }
        XCTAssertEqual(runs?.sets.first?.target, .duration(seconds: 30))
        XCTAssertEqual(runs?.sets.first?.recovery, .walk(120))
    }

    func testFitPersonGetsContinuousRun() {
        let program = generator.foundations(inputs(fit()))
        let cardio = program.weeks[0].sessions[1].plan
        let runs = cardio.blocks.filter { $0.exerciseID == ExerciseLibrary.ID.easyRun }
        XCTAssertEqual(runs.count, 1)
        XCTAssertEqual(runs.first?.sets.count, 1)
    }

    func testLoadBuildsThenDeloads() {
        let program = generator.foundations(inputs(fit(), equipment: [.dumbbells], goal: 60))
        func squatReps(week: Int) -> Int? {
            let block = program.weeks[week].sessions[0].plan.blocks.first { $0.exerciseID == "goblet-squat" }
            if case .reps(let reps) = block?.sets.first?.target { return reps }
            return nil
        }
        let reps = (0..<4).compactMap(squatReps(week:))
        XCTAssertEqual(reps.count, 4)
        XCTAssertLessThan(reps[0], reps[1])
        XCTAssertLessThan(reps[1], reps[2])
        XCTAssertLessThan(reps[3], reps[0])
    }

    func testPushUpRepsScaleFromBenchmark() {
        XCTAssertEqual(generator.pushUpReps(benchmark: 30, level: 4), 18)
        XCTAssertEqual(generator.pushUpReps(benchmark: 100, level: 5), 20)
        XCTAssertEqual(generator.pushUpReps(benchmark: 3, level: 1), 8)
    }

    func testSessionsFitDailyGoal() {
        for goal in [15, 20, 30, 45] {
            let program = generator.foundations(inputs(fit(), equipment: [.dumbbells], goal: goal))
            for week in program.weeks {
                for session in week.sessions where session.kind != .benchmark {
                    let minutes = WorkoutEstimate.seconds(for: session.plan) / 60
                    XCTAssertLessThanOrEqual(minutes, Double(goal) + 1, "\(session.plan.title) at \(goal) min")
                }
            }
        }
    }

    func testSameInputsGiveSamePlans() {
        let a = generator.foundations(inputs(fit(), equipment: [.dumbbells]))
        let b = generator.foundations(inputs(fit(), equipment: [.dumbbells]))
        XCTAssertEqual(a.weeks.map { $0.sessions.map(\.plan.blocks) }, b.weeks.map { $0.sessions.map(\.plan.blocks) })
    }

    func testGoalDefaultsWhenDecodingLegacyInputsAndPrograms() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let currentInputs = inputs(beginner())
        var inputFields = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(currentInputs)) as? [String: Any])
        inputFields.removeValue(forKey: "goal")
        inputFields.removeValue(forKey: "daysPerWeek")
        let legacyInputs = try decoder.decode(ProgramInputs.self, from: JSONSerialization.data(withJSONObject: inputFields))
        XCTAssertEqual(legacyInputs, currentInputs)

        let currentProgram = generator.foundations(currentInputs)
        var programFields = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(currentProgram)) as? [String: Any])
        programFields.removeValue(forKey: "goal")
        let legacyProgram = try decoder.decode(Program.self, from: JSONSerialization.data(withJSONObject: programFields))
        XCTAssertEqual(legacyProgram.resolvedGoal, .generalFitness)
        XCTAssertEqual(legacyProgram.weeks, currentProgram.weeks)
    }

    func testGoalsHaveDifferentWorkloads() throws {
        var input = inputs(beginner(), equipment: [.dumbbells], goal: 60, days: 6)
        func week(for goal: TrainingGoal) -> ProgramWeek {
            input.goal = goal
            return generator.foundations(input).weeks[0]
        }
        let general = week(for: .generalFitness)
        let strength = week(for: .strength)
        let muscleGrowth = week(for: .muscleGrowth)
        let endurance = week(for: .endurance)
        let mobility = week(for: .mobility)
        let returning = week(for: .returnToExercise)
        let fiveK = week(for: .fiveK)

        func squat(in week: ProgramWeek) throws -> PlannedBlock {
            try XCTUnwrap(week.sessions.flatMap(\.plan.blocks).first { $0.exerciseID == "goblet-squat" })
        }
        let generalSquat = try squat(in: general)
        let strengthSquat = try squat(in: strength)
        XCTAssertEqual(strengthSquat.sets.first?.target, .reps(5))
        XCTAssertGreaterThan(strengthSquat.sets[0].recovery.seconds, generalSquat.sets[0].recovery.seconds)
        XCTAssertGreaterThan(try squat(in: muscleGrowth).sets.count, generalSquat.sets.count)
        XCTAssertEqual(endurance.sessions.filter { $0.plan.targetZone == ZoneTwo.zone }.count, 3)
        XCTAssertEqual(mobility.sessions.filter { $0.plan.blocks.contains { $0.exerciseID == "thread-the-needle" } }.count, 4)
        XCTAssertEqual(try squat(in: returning).sets.count, 1)
        XCTAssertFalse(returning.sessions.flatMap(\.plan.blocks).contains { $0.exerciseID == ExerciseLibrary.ID.easyRun })
        let fiveKRuns = fiveK.sessions.filter { $0.kind == .cardio }.map { WorkoutEstimate.seconds(for: $0.plan) }
        XCTAssertEqual(fiveKRuns.count, 3)
        XCTAssertGreaterThan(fiveKRuns[0], fiveKRuns[1])
    }

    func testEveryGoalFitsScheduleAndAvailableEquipment() {
        for goal in TrainingGoal.allCases {
            for equipment: Set<Equipment> in [[], [.dumbbells], Set(Equipment.inventoryOptions)] {
                for days in 3...6 {
                    var input = inputs(fit(), equipment: equipment, goal: 15, days: days)
                    input.goal = goal
                    let program = generator.program(.peak, input)
                    XCTAssertEqual(program.resolvedGoal, goal)
                    XCTAssertEqual(program.weeks.map(\.isDeload), [false, false, false, true])
                    XCTAssertEqual(program.weeks.last?.sessions.last?.kind, .benchmark)
                    for week in program.weeks {
                        XCTAssertEqual(week.sessions.count, days)
                        for session in week.sessions {
                            if session.kind != .benchmark {
                                XCTAssertLessThanOrEqual(WorkoutEstimate.seconds(for: session.plan), 15 * 60,
                                                         "\(goal) · \(session.plan.title)")
                            }
                            for block in session.plan.blocks {
                                XCTAssertTrue(ExerciseLibrary.bundled.exercise(id: block.exerciseID)?
                                    .isAvailable(with: equipment) == true, block.exerciseID)
                            }
                        }
                    }
                }
            }
        }
    }

    func testBlockIdentityMakesGenerationDeterministicWithoutReusingSessionIDs() {
        for goal in TrainingGoal.allCases {
            var input = inputs(fit(), equipment: [.dumbbells], days: 6)
            input.goal = goal
            let first = generator.program(.build, input)
            XCTAssertEqual(generator.program(.build, input, id: first.id), first)
            let replacement = generator.program(.build, input)
            func ids(in program: Program) -> Set<UUID> {
                Set([program.id] + program.weeks.flatMap { $0.sessions.flatMap { [$0.id, $0.plan.id] } })
            }
            XCTAssertEqual(ids(in: first).count, 49)
            XCTAssertTrue(ids(in: first).isDisjoint(with: ids(in: replacement)))
        }
    }

    func testFiveKRunningTimeProgressesAndThenDeloads() throws {
        for benchmark in [beginner(), fit()] {
            var input = inputs(benchmark, goal: 45)
            input.goal = .fiveK
            let program = generator.foundations(input)
            let runningSeconds = try program.weeks.map { week in
                let run = try XCTUnwrap(week.sessions[0].plan.blocks.first { $0.exerciseID == ExerciseLibrary.ID.easyRun })
                return run.sets.compactMap(\.target.timeLimitSeconds).reduce(0, +)
            }
            XCTAssertGreaterThan(runningSeconds[2], runningSeconds[0])
            XCTAssertLessThan(runningSeconds[3], runningSeconds[0])
        }
    }

    func testFiveKIntervalsFitMinimumDurationAtEachBenchmarkLevel() {
        for meters in [1_400, 1_800, 2_200, 2_600, 3_000] {
            var benchmark = beginner()
            benchmark.runWalkMeters = Double(meters)
            var input = inputs(benchmark, goal: 15)
            input.goal = .fiveK
            for level in ProgramLevel.allCases {
                let program = generator.program(level, input)
                for session in program.weeks.flatMap(\.sessions) where session.kind == .cardio {
                    XCTAssertLessThanOrEqual(WorkoutEstimate.seconds(for: session.plan), 15 * 60,
                                             "\(meters) m · \(level) · \(session.plan.title)")
                }
            }
        }
    }
}

final class ProgressionTests: XCTestCase {
    let t = Date(timeIntervalSinceReferenceDate: 0)

    func set(_ index: Int, target: Int, reps: Int?, weight: Double, rpe: Int? = nil, skipped: Bool = false) -> LoggedSet {
        LoggedSet(position: WorkoutPosition(block: 0, set: index), exerciseID: "goblet-squat",
                  target: .reps(target), result: skipped ? nil : SetResult(reps: reps, weight: weight, rpe: rpe),
                  skipped: skipped, startedAt: t, endedAt: t)
    }

    func testAllSetsHitAddsIncrement() {
        let log = [set(0, target: 10, reps: 10, weight: 25), set(1, target: 10, reps: 11, weight: 25, rpe: 8)]
        XCTAssertEqual(Progression.nextWeight(for: "goblet-squat", lastSession: log), 30)
    }

    func testHighRPEHolds() {
        let log = [set(0, target: 10, reps: 10, weight: 25), set(1, target: 10, reps: 10, weight: 25, rpe: 9)]
        XCTAssertEqual(Progression.nextWeight(for: "goblet-squat", lastSession: log), 25)
    }

    func testSmallMissHoldsAndSkipHolds() {
        XCTAssertEqual(Progression.nextWeight(for: "goblet-squat",
                                              lastSession: [set(0, target: 10, reps: 9, weight: 25)]), 25)
        XCTAssertEqual(Progression.nextWeight(for: "goblet-squat",
                                              lastSession: [set(0, target: 10, reps: 10, weight: 25),
                                                            set(1, target: 10, reps: nil, weight: 25, skipped: true)]), 25)
    }

    func testBigMissDropsButNotBelowIncrement() {
        XCTAssertEqual(Progression.nextWeight(for: "goblet-squat",
                                              lastSession: [set(0, target: 10, reps: 6, weight: 25)]), 20)
        XCTAssertEqual(Progression.nextWeight(for: "goblet-squat",
                                              lastSession: [set(0, target: 10, reps: 5, weight: 5)]), 5)
    }

    func testNoHistoryReturnsNil() {
        XCTAssertNil(Progression.nextWeight(for: "goblet-squat", lastSession: []))
    }
}
