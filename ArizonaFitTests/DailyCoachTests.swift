import XCTest
@testable import ArizonaFit

final class DailyCoachTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func data(kind: SessionKind = .strengthA, exerciseID: String = "push-up",
                      target: SetTarget = .duration(seconds: 1200)) -> TrainingData {
        let plan = WorkoutPlan(title: "Scheduled workout", blocks: [
            .straightSets(exerciseID, count: 1, target: target, recovery: .none)
        ])
        let session = ProgramSession(kind: kind, plan: plan)
        var data = TrainingData()
        data.benchmarks = [BenchmarkResult(date: now, pushUps: 5, plankSeconds: 30, squatsIn60: 15, runWalkMeters: 1500)]
        data.program = Program(title: "Plan", weeks: [ProgramWeek(number: 1, isDeload: false, sessions: [session])])
        return data
    }

    private func external(symbol: String) -> ExternalWorkout {
        ExternalWorkout(id: UUID(), activityName: "Workout", symbol: symbol, sourceName: "Workout",
                        startDate: now - 1800, endDate: now - 60, durationSeconds: 1740,
                        distanceMeters: nil, activeCalories: nil)
    }

    func testOfflineResultIsDeterministicAndRecoveryTakesPriority() throws {
        let data = data()
        let context = DailyCoach.Context(data: data, now: now)
        let first = DailyCoach.recommend(context)
        XCTAssertEqual(first, DailyCoach.recommend(context))
        guard case .session(let chosen) = first.primary else { return XCTFail("Expected scheduled workout offline") }
        XCTAssertEqual(chosen.scheduled.id, try XCTUnwrap(data.program?.weeks.first?.sessions.first?.id))
        XCTAssertEqual(first.reasons, [.scheduled])
        XCTAssertTrue(data.workouts.isEmpty)

        var recovery = context
        recovery.needsWorkoutRecovery = true
        recovery.availableMinutes = 5
        XCTAssertEqual(DailyCoach.recommend(recovery).primary, .recover)
        XCTAssertTrue(DailyCoach.recommend(recovery).alternatives.isEmpty)
    }

    func testLowReadinessAndSimilarActivityChooseEasierRoutineOnlyForOwner() {
        let data = data()
        let training = external(symbol: "figure.strengthtraining.traditional")
        let owner = DailyCoach.Context(data: data, now: now, allowsHealthInputs: true,
                                       external: [training], readiness: .low)
        let result = DailyCoach.recommend(owner)
        guard case .routine = result.primary else { return XCTFail("Expected lighter routine") }
        XCTAssertEqual(result.reasons, [.lowReadiness, .recentTraining])
        XCTAssertTrue(result.alternatives.contains { if case .session = $0 { true } else { false } })
        let guest = DailyCoach.Context(data: data, now: now, allowsHealthInputs: false,
                                       external: [training], readiness: .low)
        XCTAssertEqual(DailyCoach.recommend(guest), DailyCoach.recommend(.init(data: data, now: now)))
    }

    func testOutdoorHeatChoosesIndoorPlanAndOffersCoolerHours() {
        let data = data(kind: .cardio, exerciseID: ExerciseLibrary.ID.briskWalk)
        let window = CoolerWindow(start: now + 1800, end: now + 5400, level: .comfortable, apparentCelsius: 24)
        let heat = HeatAdvice(level: .danger, apparentCelsius: 44, uvIndex: 4,
                              suggestion: .moveIndoors, coolerWindow: window)
        let result = DailyCoach.recommend(.init(data: data, now: now, heat: heat))
        guard case .indoors(let session) = result.primary else { return XCTFail("Expected indoor workout") }
        XCTAssertEqual(result.coolerWindow, window)
        XCTAssertTrue(OutdoorCardio.isOutdoor(session.remaining))
        XCTAssertTrue(result.reasons.contains(.outdoorHeat))
        XCTAssertEqual(result, DailyCoach.recommend(.init(data: data, now: now, heat: heat)))

        let strength = DailyCoach.recommend(.init(data: self.data(), now: now, heat: heat))
        XCTAssertFalse(strength.reasons.contains(.outdoorHeat))
    }

    func testTimeLimitOffersAnExistingShortRoutineAndKeepsScheduledOverride() {
        let data = data()
        let recommendation = DailyCoach.recommend(.init(data: data, now: now, availableMinutes: 5))
        guard case .routine(let routine) = recommendation.primary else { return XCTFail("Expected a short routine") }
        XCTAssertLessThanOrEqual(WorkoutEstimate.seconds(for: routine.plan), 300)
        XCTAssertEqual(recommendation.reasons, [.limitedTime(5)])
        XCTAssertTrue(recommendation.alternatives.contains { if case .session = $0 { true } else { false } })
    }

    func testSameDayOverlapCanBeDeferredWithoutMovingThePlan() throws {
        let data = data(kind: .cardio, exerciseID: ExerciseLibrary.ID.briskWalk)
        var context = DailyCoach.Context(data: data, now: now, allowsHealthInputs: true, external: [external(symbol: "figure.walk")])
        let initial = DailyCoach.recommend(context)
        XCTAssertTrue(initial.reasons.contains(.similarActivityToday))
        let deferral = try XCTUnwrap(initial.alternatives.first { if case .deferSession = $0 { true } else { false } })
        guard case .deferSession(let deferred) = deferral else { return XCTFail("Expected deferral action") }
        context.deferredSessionID = deferred.scheduled.id
        XCTAssertEqual(DailyCoach.recommend(context).reasons, [.sessionDeferred])
        XCTAssertTrue(DailyCoach.recommend(context).alternatives.contains(.session(deferred)))
        XCTAssertTrue(context.data.workouts.isEmpty)
    }

    func testEquipmentIssueDoesNotRecommendAnUnstartablePlan() {
        var data = data(exerciseID: "unavailable-exercise", target: .reps(10))
        data.profile.equipment = []
        let result = DailyCoach.recommend(.init(data: data, now: now))
        XCTAssertEqual(result.reasons, [.equipmentUnavailable])
        if case .routine(let routine) = result.primary {
            XCTAssertTrue(WorkoutRequirements(plan: routine.plan, profile: data.profile).fitsEquipment)
        } else {
            XCTAssertEqual(result.primary, .browse)
        }
    }

    func testAvailableEquipmentSubstitutionKeepsScheduledRecommendation() {
        var data = data(exerciseID: "barbell-bench-press", target: .reps(10))
        data.profile.equipment = []
        let result = DailyCoach.recommend(.init(data: data, now: now))
        guard case .session(let session) = result.primary else { return XCTFail("Expected the adapted session") }
        XCTAssertEqual(session.remaining.blocks.first?.exerciseID, "barbell-bench-press")
    }

    func testRecentLiftThatFellShortAddsProgressionReason() throws {
        var data = data(exerciseID: "goblet-squat", target: .reps(10))
        let plan = try XCTUnwrap(data.program?.weeks.first?.sessions.first?.plan)
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: now - 1800)
        engine.completeSet(SetResult(reps: 5, weight: 20), at: now - 1740)
        data.workouts = [CompletedWorkout(title: "Previous workout", summary: try XCTUnwrap(engine.summary), log: engine.log)]
        XCTAssertTrue(DailyCoach.recommend(.init(data: data, now: now)).reasons.contains(.buildBackUp))
    }
}
