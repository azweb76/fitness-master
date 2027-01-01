import XCTest
@testable import ArizonaFit

@MainActor
final class WeekDayTapTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Phoenix")!
        return calendar
    }

    /// The week of Dec 31, 2026 (Sunday Dec 27 to Saturday Jan 2), with workouts on Mon, Wed, Thu and Sat,
    /// and two on Friday Jan 1.
    private func week() -> (data: TrainingData, days: [TrainingDay], titles: [TrainingDay: [String]]) {
        let evening = calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 17, minute: 44))!
        let days = TrainingDay.week(containing: evening, calendar: calendar)
        let planned: [(Int, String)] = [(1, "Upper"), (3, "Lower"), (4, "Intervals"), (5, "Zone 2"), (5, "Mobility"), (6, "Full body")]
        var sessions: [ProgramSession] = []
        var entries: [TrainingSchedule.Entry] = []
        var titles: [TrainingDay: [String]] = [:]
        for (index, title) in planned {
            let session = ProgramSession(kind: .strengthA, plan: WorkoutPlan(title: title, blocks: []))
            sessions.append(session)
            entries.append(.init(id: session.id, kind: .strengthA, day: days[index], workoutTitle: title))
            titles[days[index], default: []].append(title)
        }
        var data = TrainingData()
        let program = Program(title: "Winter", weeks: [ProgramWeek(number: 1, isDeload: false, sessions: sessions)])
        data.program = program
        var schedule = TrainingSchedule(programID: program.id, weekdays: [2, 4, 5, 6, 7], updatedAt: evening)
        schedule.entries = entries
        data.trainingSchedule = schedule
        return (data, days, titles)
    }

    func testTheWeekCrossingTheNewYearIsSundayToSaturday() {
        let days = week().days
        XCTAssertEqual(days.first, TrainingDay(calendar.date(from: DateComponents(year: 2026, month: 12, day: 27))!, calendar: calendar))
        XCTAssertEqual(days.last, TrainingDay(calendar.date(from: DateComponents(year: 2027, month: 1, day: 2))!, calendar: calendar))
    }

    func testEachDayOpensItsOwnWorkoutsAndNoOtherDays() {
        let (data, days, titles) = week()
        for day in days {
            let opened = TrainingWeekOverview.entriesOpened(on: day, in: data)
            XCTAssertTrue(opened.allSatisfy { $0.day == day }, "\(day)")
            XCTAssertEqual(opened.compactMap(\.workoutTitle).sorted(), (titles[day] ?? []).sorted(), "\(day)")
            XCTAssertEqual(TrainingWeekOverview.opensSomething(on: day, in: data), titles[day] != nil)
        }
        // Dec 31 opens Intervals, not Saturday Jan 2's Full body.
        XCTAssertEqual(TrainingWeekOverview.entriesOpened(on: days[4], in: data).map(\.workoutTitle), ["Intervals"])
    }

    func testADayWhoseWorkoutIsNoLongerInThePlanStillOpensIt() {
        let fixture = week()
        var data = fixture.data
        let days = fixture.days
        data.program?.weeks[0].sessions.removeAll { $0.plan.title == "Intervals" }
        XCTAssertEqual(TrainingWeekOverview.entriesOpened(on: days[4], in: data).map(\.workoutTitle), ["Intervals"])
    }

    func testADayWhoseWorkoutWasMissedAndMovedOpensThatWorkout() throws {
        let fixture = week()
        var data = fixture.data
        let days = fixture.days
        let index = try XCTUnwrap(data.trainingSchedule?.entries.firstIndex { $0.workoutTitle == "Upper" })
        data.trainingSchedule?.entries[index].day = days[2]
        data.trainingSchedule?.entries[index].missedDays = [days[1]]
        XCTAssertEqual(TrainingWeekOverview.entriesOpened(on: days[1], in: data).map(\.workoutTitle), ["Upper"])
        XCTAssertEqual(TrainingWeekOverview.entriesOpened(on: days[2], in: data).map(\.workoutTitle), ["Upper"])
        XCTAssertFalse(TrainingWeekOverview.opensSomething(on: days[0], in: data))
    }

    func testAScheduledExerciseOpensItsOwnSettings() {
        let first = CustomItem(exerciseID: "push-up", sets: 1, goal: .reps(8), restSeconds: 0)
        let second = CustomItem(exerciseID: "push-up", sets: 1, goal: .reps(12), restSeconds: 0)
        let workout = CustomWorkout(name: "Push", items: [first, second])
        XCTAssertEqual(workout.plan.blocks.map { workout.itemID(for: $0) }, [first.id, second.id])
        var unlinked = workout.plan.blocks[1]
        unlinked.customItemID = nil
        XCTAssertEqual(workout.itemID(for: unlinked), first.id)
        unlinked.exerciseID = "plank"
        XCTAssertNil(workout.itemID(for: unlinked))
    }

    func testASwappedExerciseStillOpensTheOneItReplaced() throws {
        let fly = CustomItem(exerciseID: "db-rear-delt-fly", sets: 3, goal: .reps(10), restSeconds: 60)
        let pushUps = (0..<2).map { _ in CustomItem(exerciseID: "push-up", sets: 1, goal: .reps(8), restSeconds: 0) }
        let workout = CustomWorkout(name: "Pull", items: [fly] + pushUps)
        // A copy scheduled before blocks were linked, or whose links are out of date.
        var scheduled = workout.plan
        scheduled.blocks[0].customItemID = nil
        scheduled.blocks[1].customItemID = UUID()
        scheduled.blocks[2].customItemID = nil
        var profile = TrainingProfile()
        profile.lowSpinalLoad = true
        let prepared = EquipmentPrescription(plan: workout.linking(scheduled), targets: nil, profile: profile,
                                             equipment: Set(Equipment.allCases)).plan
        XCTAssertNotEqual(prepared.blocks.first?.exerciseID, "db-rear-delt-fly")
        XCTAssertEqual(prepared.blocks.map { workout.itemID(for: $0) }, [fly.id] + pushUps.map(\.id))
    }

    func testACalendarEntryFindsItsSavedWorkout() {
        let push = CustomWorkout(name: "Push", items: [.init(exerciseID: "push-up", sets: 1, goal: .reps(8), restSeconds: 0)])
        let assignment = CustomTrainingPlan.Assignment(kind: .strengthA, source: .customWorkout(push.id))
        let session = ProgramSession(kind: .strengthA, plan: push.plan, customAssignmentID: assignment.id)
        let day = week().days[1]
        var data = TrainingData()
        data.customWorkouts = [push]
        data.customTrainingPlans = [CustomTrainingPlan(name: "Strength", weekdays: [2: [assignment]])]
        data.program = Program(title: "Plans", weeks: [ProgramWeek(number: 1, isDeload: false, sessions: [session])])
        // The session wins over the title saved on the entry, which can be out of date.
        XCTAssertEqual(data.savedWorkout(for: .init(id: session.id, kind: .strengthA, day: day, workoutTitle: "Old name"))?.id, push.id)
        // An older entry without its session is found by name.
        let old = TrainingSchedule.Entry(id: UUID(), kind: .strengthA, day: day, workoutTitle: "Push")
        XCTAssertEqual(data.savedWorkout(for: old)?.id, push.id)
        // Two workouts with that name: neither is a safe guess.
        var copy = push
        copy.id = UUID()
        data.customWorkouts.append(copy)
        XCTAssertNil(data.savedWorkout(for: old))
    }
}
