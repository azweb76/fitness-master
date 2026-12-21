import XCTest
@testable import ArizonaFit

final class TrainingScheduleTests: XCTestCase {
    private func calendar(_ zone: String = "America/Los_Angeles", firstWeekday: Int = 2) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private func date(_ day: Int, hour: Int = 12, in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour))!
    }

    private func fixture(calendar: Calendar, weekdays: Set<Int> = [2, 4, 6]) -> TrainingData {
        let first = date(8, in: calendar)
        let plan = WorkoutPlan(title: "Training", blocks: [
            .straightSets(ExerciseLibrary.ID.briskWalk, count: 1, target: .duration(seconds: 900), recovery: .none)
        ])
        let program = Program(title: "Block", weeks: [
            ProgramWeek(number: 1, isDeload: false, sessions: [
                ProgramSession(kind: .cardio, plan: plan), ProgramSession(kind: .easy, plan: plan),
                ProgramSession(kind: .cardio, plan: plan)
            ])
        ])
        var data = TrainingData()
        data.program = program
        data.programStartedAt = first
        data.benchmarks = [BenchmarkResult(date: first, pushUps: 8, plankSeconds: 30, squatsIn60: 15, runWalkMeters: 1500)]
        var schedule = TrainingSchedule(programID: program.id, weekdays: weekdays, updatedAt: first)
        schedule.arrange(program: program, from: TrainingDay(first, calendar: calendar), completed: [], calendar: calendar)
        data.trainingSchedule = schedule
        return data
    }

    func testMovesAndSwapsKeepSessionIDsAndPastMisses() throws {
        let calendar = calendar()
        let data = fixture(calendar: calendar)
        let original = try XCTUnwrap(data.activeSchedule)
        let entries = original.entries
        let ids = Set(entries.map(\.id))
        let today = entries[0].day
        XCTAssertNil(original.move(id: entries[0].id, to: entries[1].day, today: today,
                                   completed: [], allowSwap: false, activeIDs: ids))
        let swapped = try XCTUnwrap(original.move(id: entries[0].id, to: entries[1].day, today: today,
                                                  completed: [], allowSwap: true, activeIDs: ids))
        XCTAssertEqual(swapped.entries.map(\.id), entries.map(\.id))
        XCTAssertEqual(swapped.entries[1].day, entries[0].day)
        XCTAssertEqual(swapped.entries[0].day, entries[1].day)
        let tomorrow = today.adding(1, calendar: calendar)
        XCTAssertEqual(original.status(of: entries[0], today: tomorrow, log: TrainingLog(workouts: []), calendar: calendar), .missed)
        let moved = try XCTUnwrap(original.move(id: entries[0].id, to: tomorrow, today: tomorrow,
                                                completed: [], allowSwap: false, activeIDs: ids))
        XCTAssertEqual(moved.entries[0].missedDays, [today])
        XCTAssertEqual(moved.entries[0].day, tomorrow)
        XCTAssertEqual(original.entries[0].day, today)
    }

    func testVacationPreservesMissesAndResumesOnPreferredDaysInOrder() throws {
        let calendar = calendar()
        var data = fixture(calendar: calendar)
        let original = try XCTUnwrap(data.activeSchedule)
        let entries = original.entries
        let ids = Set(entries.map(\.id))
        let start = entries[0].day.adding(1, calendar: calendar)
        let end = TrainingDay(date(14, in: calendar), calendar: calendar)
        let vacation = TrainingSchedule.Pause(start: start, end: end)
        let paused = try XCTUnwrap(original.pausing(vacation, today: start, completed: [], activeIDs: ids, calendar: calendar))
        data.trainingSchedule = paused
        XCTAssertEqual(paused.entries.map(\.id), entries.map(\.id))
        XCTAssertEqual(paused.entries.map(\.day.day), [8, 15, 17])
        XCTAssertEqual(paused.status(onEmptyDay: start), .paused)
        XCTAssertEqual(paused.status(of: paused.entries[0], today: start, log: TrainingLog(workouts: []), calendar: calendar), .missed)
        XCTAssertEqual(TodayPlan(data: data, now: date(14, in: calendar), calendar: calendar).action, .calendar(.paused))
        XCTAssertEqual(data.scheduledSession(on: date(15, in: calendar), calendar: calendar)?.session.id, entries[1].id)
    }

    func testMissedSessionSuggestionUsesFreePreferredDayAndRest() throws {
        let calendar = calendar()
        let data = fixture(calendar: calendar, weekdays: [2, 3, 4, 5, 6])
        let schedule = try XCTUnwrap(data.activeSchedule)
        let today = TrainingDay(date(9, in: calendar), calendar: calendar)
        let suggestion = try XCTUnwrap(schedule.suggestedMove(today: today, completed: [],
                                                             activeIDs: Set(schedule.entries.map(\.id)), calendar: calendar))
        XCTAssertEqual(suggestion.entry.id, schedule.entries[0].id)
        // Wednesday is demanding, so Thursday is too soon.
        XCTAssertEqual(suggestion.day.day, 12)
        XCTAssertFalse(schedule.entries.contains { $0.day == suggestion.day })
    }

    func testCoachWatchAndRemindersAllFollowTheCalendar() throws {
        let calendar = calendar()
        var data = fixture(calendar: calendar)
        let entries = try XCTUnwrap(data.activeSchedule?.entries)
        let monday = date(8, hour: 8, in: calendar)
        let tuesday = date(9, in: calendar)
        let wednesday = date(10, in: calendar)
        var context = DailyCoach.Context(data: data, now: tuesday, calendar: calendar)
        XCTAssertEqual(DailyCoach.recommend(context).primary, .calendar(.rest))
        context.needsWorkoutRecovery = true
        XCTAssertEqual(DailyCoach.recommend(context).primary, .recover)
        let watch = WatchContext.make(from: data, now: monday, calendar: calendar)
        XCTAssertEqual(watch.programWorkout(on: monday, calendar: calendar)?.programSessionID, entries[0].id)
        XCTAssertNil(watch.programWorkout(on: tuesday, calendar: calendar))
        XCTAssertEqual(watch.programWorkout(on: wednesday, calendar: calendar)?.programSessionID, entries[1].id)
        XCTAssertEqual(ReminderText.slots(data: data, now: monday, hour: 9, minute: 0,
                                          goalMinutes: 30, calendar: calendar).map(\.sessionID), entries.map(\.id))
        let schedule = try XCTUnwrap(data.activeSchedule)
        data.trainingSchedule = schedule.move(id: entries[0].id, to: TrainingDay(tuesday, calendar: calendar),
                                              today: entries[0].day, completed: [], allowSwap: false,
                                              activeIDs: Set(entries.map(\.id)))
        XCTAssertEqual(TodayPlan(data: data, now: monday, calendar: calendar).action, .calendar(.rest))
        XCTAssertEqual(data.scheduledSession(on: tuesday, calendar: calendar)?.session.id, entries[0].id)
        XCTAssertEqual(ReminderText.slots(data: data, now: monday, hour: 9, minute: 0, goalMinutes: 30,
                                          calendar: calendar).first?.day.day, 9)
    }

    func testCalendarDatesSurviveTravelDSTAndWeekStart() throws {
        let pacific = calendar()
        let tokyo = calendar("Asia/Tokyo")
        let saturday = TrainingDay(date(13, in: pacific), calendar: pacific)
        let sunday = saturday.adding(1, calendar: pacific)
        let monday = sunday.adding(1, calendar: pacific)
        XCTAssertEqual(sunday.day, 14)
        XCTAssertEqual(monday.date(in: pacific).timeIntervalSince(sunday.date(in: pacific)), 23 * 3600)
        XCTAssertEqual(TrainingDay(sunday.date(in: tokyo), calendar: tokyo), sunday)
        XCTAssertEqual(sunday.weekday(in: tokyo), sunday.weekday(in: pacific))

        var data = fixture(calendar: pacific)
        let entry = try XCTUnwrap(data.activeSchedule?.entries.first)
        data.trainingSchedule?.entries = [TrainingSchedule.Entry(id: entry.id, kind: entry.kind, day: sunday)]
        XCTAssertEqual(data.scheduledSession(on: date(14, in: tokyo), calendar: tokyo)?.session.id, entry.id)
        let mondayStart = WeeklyReport.make(weekOf: date(13, in: pacific), data: data, calendar: pacific)
        let sundayStart = calendar(firstWeekday: 1)
        XCTAssertEqual(TrainingDay.week(containing: date(13, in: pacific), calendar: pacific).map(\.day), Array(8...14))
        XCTAssertEqual(TrainingDay.week(containing: date(13, in: sundayStart), calendar: sundayStart).map(\.day), Array(7...13))
        XCTAssertEqual(mondayStart?.scheduledSessions, 1)
        XCTAssertNil(WeeklyReport.make(weekOf: date(13, in: sundayStart), data: data, calendar: sundayStart))
        let slots = ReminderText.slots(data: data, now: date(13, in: pacific), hour: 2, minute: 30,
                                      goalMinutes: 30, calendar: pacific)
        XCTAssertEqual(slots.first?.day, sunday)
    }

    @MainActor
    func testImportedCreditIsOwnerOnlyPersistsAndCountsActivityOnce() async throws {
        let calendar = calendar()
        var data = fixture(calendar: calendar)
        let schedule = try XCTUnwrap(data.activeSchedule)
        let start = date(8, hour: 15, in: calendar)
        let workout = ExternalWorkout(id: UUID(), activityName: "Walk", symbol: "figure.walk", sourceName: "Workout",
                                      startDate: start, endDate: start + 1800, durationSeconds: 1800,
                                      distanceMeters: 2000, activeCalories: nil)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let owner = JSONFileStore<TrainingData>(url: folder.appendingPathComponent("owner.json"))
        let guest = JSONFileStore<TrainingData>(url: folder.appendingPathComponent("guest.json"))
        try owner.save(data)
        try guest.save(data)
        let store = TrainingStore(file: owner)
        XCTAssertFalse(store.canCredit(workout, to: schedule.entries[1], now: start))
        XCTAssertTrue(store.creditImportedWorkout(workout, to: schedule.entries[0], now: start + 3600))
        XCTAssertFalse(store.creditImportedWorkout(workout, to: schedule.entries[1], now: start + 3600))
        store.retryLoad()
        let log = store.log(including: [workout])
        XCTAssertEqual(log.completedSessionIDs, [schedule.entries[0].id])
        XCTAssertEqual(log.history.count, 1)
        XCTAssertTrue(store.data.workouts.isEmpty)
        data = store.data
        let report = try XCTUnwrap(WeeklyReport.make(weekOf: start, data: data, external: [workout], calendar: calendar))
        XCTAssertEqual(report.workouts, 1)
        XCTAssertEqual(report.minutes, 30)
        XCTAssertEqual(report.scheduledSessionsCompleted, 1)

        store.load(file: guest, isPrimaryUser: false)
        XCTAssertFalse(store.creditImportedWorkout(workout, to: schedule.entries[0]))
        XCTAssertTrue(store.log(including: [workout]).history.isEmpty)
        XCTAssertTrue(store.log.completedSessionIDs.isEmpty)
    }

    func testLateCompletionPreservesTheMissInCalendarAndReport() throws {
        let calendar = calendar()
        var data = fixture(calendar: calendar)
        let schedule = try XCTUnwrap(data.activeSchedule)
        let entry = try XCTUnwrap(schedule.entries.first)
        let late = date(9, in: calendar)
        data.importedSessionCredits[UUID()] = ImportedSessionCredit(sessionID: entry.id, completedAt: late)
        let log = TrainingLog(workouts: [], importedCredits: data.importedSessionCredits)
        XCTAssertEqual(schedule.status(of: entry, today: TrainingDay(late, calendar: calendar),
                                       log: log, calendar: calendar), .completedLate)
        let report = try XCTUnwrap(WeeklyReport.make(weekOf: late, data: data, calendar: calendar))
        XCTAssertEqual(report.scheduledSessionsCompleted, 0)
        XCTAssertEqual(report.scheduledSessionsCompletedLate, 1)
        XCTAssertEqual(report.missedSessions, 2)
    }

    func testEarlyCreditFollowsAssignedWeekAndSyncMergesEdits() throws {
        let calendar = calendar()
        var data = fixture(calendar: calendar)
        let original = try XCTUnwrap(data.activeSchedule)
        let id = original.entries[0].id
        let day = TrainingDay(date(15, in: calendar), calendar: calendar)
        var remote = data
        remote.trainingSchedule?.entries[0].day = day
        remote.trainingSchedule?.updatedAt = date(9, in: calendar)
        data.trainingSchedule?.entries[0].missedDays = [original.entries[0].day]
        let sampleID = UUID()
        data.importedSessionCredits[sampleID] = ImportedSessionCredit(sessionID: id, completedAt: date(12, in: calendar))
        let merged = TrainingMerge.merge(local: data, remote: remote)
        XCTAssertEqual(merged.activeSchedule?.entries[0].day, day)
        XCTAssertEqual(merged.activeSchedule?.entries[0].missedDays, [original.entries[0].day])
        XCTAssertEqual(merged.importedSessionCredits, data.importedSessionCredits)
        XCTAssertEqual(TrainingMerge.merge(local: remote, remote: data).trainingSchedule, merged.trainingSchedule)
        XCTAssertNil(merged.scheduledSession(on: day.date(in: calendar), calendar: calendar))
        let report = try XCTUnwrap(WeeklyReport.make(weekOf: day.date(in: calendar), data: merged, calendar: calendar))
        XCTAssertEqual(report.scheduledSessionsCompleted, 1)
        XCTAssertEqual(report.workouts, 0)
    }
}
