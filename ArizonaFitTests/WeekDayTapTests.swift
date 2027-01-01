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

    func testADayWhoseWorkoutIsntInThePlanOpensNothing() {
        let fixture = week()
        var data = fixture.data
        let days = fixture.days
        data.program?.weeks[0].sessions.removeAll { $0.plan.title == "Intervals" }
        XCTAssertTrue(TrainingWeekOverview.entriesOpened(on: days[4], in: data).isEmpty)
    }
}
