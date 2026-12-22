import XCTest
@testable import ArizonaFit

@MainActor
final class CustomTrainingPlanTests: XCTestCase {
    private let calendar = Calendar.current

    private var monday: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12))!
    }

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: monday)!
    }

    private func withStore(_ run: (TrainingStore) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try run(TrainingStore(file: .init(url: folder.appendingPathComponent("training.json"))))
    }

    private func template(_ name: String) -> CustomTrainingPlan.Assignment {
        var plan = QuickWorkouts.mobility
        plan.title = name
        return .init(kind: .easy, source: .template(plan))
    }

    func testNamedPlansRotateEachWeekdayAndRespectEndDate() throws {
        try withStore { store in
            let upper = template("Upper")
            let spin = template("Spin")
            let mobility = template("Mobility")
            let first = CustomTrainingPlan(name: "Winter", weekdays: [2: [upper, spin], 4: [mobility]])
            XCTAssertTrue(store.saveCustomTrainingPlan(first, replacing: nil, activate: false, now: monday))
            XCTAssertNil(store.data.program)
            let saved = try XCTUnwrap(store.data.customTrainingPlans.first)
            XCTAssertTrue(store.saveCustomTrainingPlan(saved, replacing: saved, activate: true, now: monday))
            XCTAssertEqual(store.data.scheduledSession(on: day(0))?.session.plan.title, "Upper")
            XCTAssertEqual(store.data.scheduledSession(on: day(2))?.session.plan.title, "Mobility")
            XCTAssertEqual(store.data.scheduledSession(on: day(7))?.session.plan.title, "Spin")
            XCTAssertEqual(store.data.scheduledSession(on: day(9))?.session.plan.title, "Mobility")
            XCTAssertEqual(store.data.scheduledSession(on: day(14))?.session.plan.title, "Upper")
            guard case .session(let current, _, _, _, _) = TodayPlan(data: store.data, now: monday).action else {
                return XCTFail("A custom plan should work without a benchmark")
            }
            XCTAssertEqual(current.plan.title, "Upper")

            let second = CustomTrainingPlan(name: "Spring", duration: .endsOn(TrainingDay(day(8), calendar: calendar)),
                                            weekdays: [2: [spin]])
            XCTAssertTrue(store.saveCustomTrainingPlan(second, replacing: nil, activate: true, now: day(1)))
            XCTAssertEqual(store.data.customTrainingPlans.count, 2)
            XCTAssertEqual(store.data.scheduledSession(on: day(7))?.session.plan.title, "Spin")
            XCTAssertNil(store.data.scheduledSession(on: day(14)))
            store.retryLoad()
            XCTAssertEqual(store.data.activeCustomPlan?.name, "Spring")
            XCTAssertEqual(store.data.activeSchedule?.entries.filter { $0.day >= TrainingDay(day(1), calendar: calendar) }.count, 1)
        }
    }

    func testEditingLiveWorkoutRefreshesUpcomingWithSameIDAndPreservesStartedSession() throws {
        try withStore { store in
            let bike = try XCTUnwrap(ExerciseLibrary.bundled.exercise(id: "air-bike"))
            var intervals = CustomItem(exercise: bike)
            intervals.goal = .seconds(60)
            intervals.sets = 3
            intervals.restSeconds = 0
            intervals.targetRPEBySet = [0: 6, 1: 8, 2: 10]
            var workout = CustomWorkout(name: "Bike intervals", items: [intervals])
            XCTAssertTrue(store.saveCustom(workout, now: monday))
            let assignment = CustomTrainingPlan.Assignment(kind: .cardio, source: .customWorkout(workout.id))
            let draft = CustomTrainingPlan(name: "Bike days", weekdays: [2: [assignment]])
            XCTAssertTrue(store.saveCustomTrainingPlan(draft, replacing: nil, activate: true, now: monday))
            let first = try XCTUnwrap(store.data.scheduledSession(on: monday)?.session)
            let second = try XCTUnwrap(store.data.scheduledSession(on: day(7))?.session)
            XCTAssertEqual(first.plan.blocks[0].sets.map(\.targetRPE), [6, 8, 10])
            XCTAssertTrue(first.plan.blocks[0].sets.allSatisfy { $0.target == .duration(seconds: 60) })

            let partial = CompletedWorkout(programSessionID: first.id, kind: .cardio, title: first.plan.title,
                summary: WorkoutSummary(startedAt: monday, endedAt: monday + 60, activeSeconds: 60,
                                        completedSets: 1, skippedSets: 0, volume: 0, endedEarly: true), log: [],
                programCredit: ProgramWorkoutCredit(requiredSetCount: 3, creditedPositions: [.init(block: 0, set: 0)],
                                                    adapted: false, attemptWasPartial: true))
            XCTAssertTrue(store.record(partial))
            workout.name = "Updated bike"
            workout.items[0].targetRPEBySet = [0: 5, 1: 7, 2: 9]
            XCTAssertTrue(store.saveCustom(workout, now: monday + 120))
            XCTAssertEqual(store.data.scheduledSession(on: monday)?.session, first)
            let next = try XCTUnwrap(store.data.scheduledSession(on: day(7))?.session)
            XCTAssertEqual(next.id, second.id)
            XCTAssertEqual(next.plan.title, "Updated bike")
            XCTAssertEqual(next.plan.blocks[0].sets.map(\.targetRPE), [5, 7, 9])
            XCTAssertEqual(store.log.prescription(for: first).plan.blocks[0].sets.map(\.targetRPE), [8, 10])
            XCTAssertEqual(store.data.workouts, [partial])
            store.retryLoad()
            XCTAssertEqual(store.data.scheduledSession(on: day(7))?.session, next)
        }
    }

    func testDevicesExtendingTheSameRotationUseTheSameSessionID() throws {
        try withStore { store in
            let draft = CustomTrainingPlan(name: "Weekdays", weekdays: [2: [template("A"), template("B")]])
            XCTAssertTrue(store.saveCustomTrainingPlan(draft, replacing: nil, activate: true, now: monday))
            let plan = try XCTUnwrap(store.data.activeCustomPlan)
            var phone = store.data
            var tablet = store.data
            let target = TrainingDay(day(70), calendar: calendar)
            phone.refreshCustomPlan(plan, now: day(5), calendar: calendar, through: target)
            tablet.refreshCustomPlan(plan, now: day(7), calendar: calendar, through: target)
            let phoneID = try XCTUnwrap(phone.scheduledSession(on: day(70))?.session.id)
            XCTAssertEqual(tablet.scheduledSession(on: day(70))?.session.id, phoneID)
        }
    }

    func testPlanEditsAndExtensionKeepTheOriginalWeekdayRotation() throws {
        try withStore { store in
            let a = template("A")
            let b = template("B")
            let c = template("C")
            let draft = CustomTrainingPlan(name: "Rotation", weekdays: [2: [a, b, c]])
            XCTAssertTrue(store.saveCustomTrainingPlan(draft, replacing: nil, activate: true, now: monday))
            let current = try XCTUnwrap(store.data.activeCustomPlan)
            let originalEntry = try XCTUnwrap(store.data.activeSchedule?.entries.first)
            var edit = current
            edit.weekdays[4] = [a]
            XCTAssertTrue(store.saveCustomTrainingPlan(edit, replacing: current, activate: false, now: day(1)))
            XCTAssertEqual(store.data.activeSchedule?.entries.first, originalEntry)
            XCTAssertEqual(store.data.scheduledSession(on: day(2))?.session.plan.title, "A")
            XCTAssertEqual(store.data.scheduledSession(on: day(7))?.session.plan.title, "B")
            let distant = day(70)
            store.extendCustomCalendar(through: TrainingDay(distant, calendar: calendar), now: day(1))
            XCTAssertEqual(store.data.scheduledSession(on: distant)?.session.plan.title, "B")
            XCTAssertEqual(Set(store.data.activeSchedule?.entries.map(\.day) ?? []).count,
                           store.data.activeSchedule?.entries.count)
        }
    }
}
