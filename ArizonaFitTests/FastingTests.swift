import XCTest
import UserNotifications
@testable import ArizonaFit

final class FastingTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = .gmt
        return calendar
    }

    func testDefaultsAndPlanToEndAtWakeTime() {
        var state = FastingState()
        XCTAssertEqual(state.goalHours, 12)
        XCTAssertEqual(state.weeklyGoal, 2)
        XCTAssertFalse(state.isEnabled)

        state.planToEnd(at: 7 * 60 + 30)
        XCTAssertEqual(state.plannedStartMinute, 19 * 60 + 30)
        XCTAssertEqual(state.plannedEndMinute(on: 2), 7 * 60 + 30)
        XCTAssertTrue(state.startReminderDays.isEmpty)
    }

    func testTheTodayCircleShowsAPlusOnlyPastAGoal() throws {
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 19)))
        var state = FastingState()
        state.isEnabled = true
        state.weeklyGoal = 3
        XCTAssertNil(TodayFastingProgress.pastGoalLabel(state, count: 2, at: start))
        XCTAssertNil(TodayFastingProgress.pastGoalLabel(state, count: 3, at: start))
        XCTAssertEqual(TodayFastingProgress.pastGoalLabel(state, count: 5, at: start), "Past your weekly goal")

        state.start(at: start)
        let goal = start + 12 * 3600
        XCTAssertNil(TodayFastingProgress.pastGoalLabel(state, count: 3, at: goal + 59))
        XCTAssertEqual(TodayFastingProgress.pastGoalLabel(state, count: 3, at: goal + 60), "Past this fast’s goal")
        XCTAssertEqual(TodayFastingProgress.pastGoalLabel(state, count: 4, at: goal + 60), "Past your weekly goal, Past this fast’s goal")
    }

    func testPlannedDaysUseTheirOwnDurationAndOtherDaysUseTheDefault() throws {
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 19)))
        let tuesday = monday + 24 * 3600
        let wednesday = tuesday + 24 * 3600
        var state = FastingState()
        state.isEnabled = true
        state.remindAtGoal = true
        state.plannedWeekdays = [2, 4]
        state.setDuration(10, on: 2)
        state.setDuration(14, on: 4)
        XCTAssertEqual(state.plannedEndMinute(on: 2), 5 * 60)
        XCTAssertEqual(state.plannedEndMinute(on: 4), 9 * 60)

        state.start(at: monday, calendar: calendar)
        XCTAssertEqual(state.active?.goalHours, 10)
        XCTAssertEqual(state.goalReminderDate(after: monday), monday + 10 * 3600)
        state.setDuration(11, on: 2)
        state.end(at: monday + 10 * 3600)
        XCTAssertEqual(state.completedThisWeek(at: tuesday, calendar: calendar), 1)

        state.start(at: tuesday, calendar: calendar)
        XCTAssertEqual(state.active?.goalHours, 12)
        state.end(at: tuesday + 12 * 3600)
        state.start(at: wednesday, calendar: calendar)
        XCTAssertEqual(state.active?.goalHours, 14)
        state.end(at: wednesday + 13 * 3600)
        XCTAssertEqual(state.completedThisWeek(at: wednesday + 14 * 3600, calendar: calendar), 2)

        state.setDuration(nil, on: 4)
        XCTAssertEqual(state.duration(on: 4), 12)
    }

    func testOlderScheduleUsesSavedDefaultAndWeekdayOverridesSurviveCoding() throws {
        var previous = FastingState()
        previous.goalHours = 13
        previous.plannedWeekdays = [2, 4]
        let data = try JSONEncoder().encode(previous)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(fields["weekdayDurations"])

        var state = try JSONDecoder().decode(FastingState.self, from: data)
        XCTAssertEqual(state.plannedWeekdays, [2, 4])
        XCTAssertEqual(state.duration(on: 2), 13)
        state.setDuration(10, on: 2)
        let reopened = try JSONDecoder().decode(FastingState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(reopened.duration(on: 2), 10)
        XCTAssertEqual(reopened.duration(on: 4), 13)
    }

    func testCountsOnlyFinishedFastsThatMetTheirOwnGoalInTheCurrentWeek() throws {
        let sunday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 9)))
        let monday = sunday.addingTimeInterval(24 * 3600)
        let tuesday = monday.addingTimeInterval(24 * 3600)
        var state = FastingState()
        state.isEnabled = true
        state.start(at: sunday)
        state.end(at: sunday + 12 * 3600)
        state.start(at: monday)
        state.end(at: monday + 11 * 3600)
        state.start(at: tuesday)
        state.goalHours = 13
        state.start(at: tuesday + 3600)

        XCTAssertEqual(state.active?.goalHours, 12)
        XCTAssertEqual(state.active?.progress(at: tuesday + 6 * 3600), 0.5)
        XCTAssertEqual(state.completedThisWeek(at: tuesday + 12 * 3600, calendar: calendar), 0)
        let later = tuesday + 13 * 3600
        XCTAssertEqual(state.active?.progress(at: later), 1)
        XCTAssertEqual(state.active?.elapsed(at: later), 13 * 3600)
        XCTAssertEqual(state.completedThisWeek(at: later, calendar: calendar), 0)
        state.end(at: later)
        XCTAssertEqual(state.history.last?.endedAt, later)
        XCTAssertEqual(state.completedThisWeek(at: later, calendar: calendar), 1)
        XCTAssertNil(state.active)
    }

    func testReminderRequestsFollowSelectedDaysAndActiveGoal() throws {
        let now = Date(timeIntervalSince1970: 1_792_000_000)
        var state = FastingState()
        state.isEnabled = true
        state.plannedWeekdays = [2, 5]
        state.remindAtPlannedStart = true
        state.remindAtGoal = true
        state.start(at: now)

        // While the fast runs, only the goal reminder is scheduled.
        let requests = ReminderScheduler.fastingRequests(for: state, now: now)
        XCTAssertEqual(requests.count, 1)

        let goal = try XCTUnwrap(requests.last)
        let trigger = try XCTUnwrap(goal.trigger as? UNCalendarNotificationTrigger)
        XCTAssertFalse(trigger.repeats)
        XCTAssertEqual(calendar.date(from: trigger.dateComponents), now + 12 * 3600)
        XCTAssertEqual(ReminderScheduler.fastingRequest(for: goal.identifier, action: UNNotificationDefaultActionIdentifier),
                       .showToday)
        XCTAssertTrue(ReminderScheduler.fastingRequests(for: state, now: now + 12 * 3600).isEmpty)
        state.end(at: now + 3600)
        // Ended: the weekly start reminders come back, and the goal reminder goes.
        let after = ReminderScheduler.fastingRequests(for: state, now: now + 3600)
        XCTAssertEqual(after.count, 2)
        let starts = after.compactMap { $0.trigger as? UNCalendarNotificationTrigger }.filter(\.repeats)
        XCTAssertEqual(starts.compactMap { $0.dateComponents.weekday }, [2, 5])
        XCTAssertEqual(starts.map { $0.dateComponents.hour }, [19, 19])
        state.isEnabled = false
        XCTAssertTrue(ReminderScheduler.fastingRequests(for: state, now: now + 3600).isEmpty)
    }

    /// A weekly start reminder used to stay scheduled during a fast, so it fired while the timer was running.
    func testNoStartReminderWhileAFastRunsHoweverItStarted() throws {
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 17)))
        var state = FastingState()
        state.isEnabled = true
        state.plannedWeekdays = [2, 3, 4]
        state.remindAtPlannedStart = true
        state.remindAtGoal = true
        XCTAssertEqual(ReminderScheduler.fastingRequests(for: state, now: monday).count, 3)

        // Started by hand two hours before the 7 PM reminder, and running past the next days' planned starts.
        let logged = state
        XCTAssertTrue(state.log(.start(monday - 3600), now: monday, calendar: calendar))
        XCTAssertTrue(FastingStore.remindersChange(from: logged, to: state))
        let running = ReminderScheduler.fastingRequests(for: state, now: monday + 30 * 3600)
        XCTAssertFalse(running.contains { $0.identifier.hasPrefix("fasting-start-") })

        // Started from the watch or Siri goes through the same state change.
        var tapped = logged
        tapped.start(at: monday, calendar: calendar)
        XCTAssertTrue(FastingStore.remindersChange(from: logged, to: tapped))
        XCTAssertEqual(ReminderScheduler.fastingRequests(for: tapped, now: monday).map(\.identifier), ["fasting-goal"])

        // Ended early, after that day's reminder time: the weekly reminders come back for the next planned days.
        let beforeEnd = state
        state.end(at: monday + 3 * 3600)
        XCTAssertTrue(FastingStore.remindersChange(from: beforeEnd, to: state))
        XCTAssertEqual(ReminderScheduler.fastingRequests(for: state, now: monday + 3 * 3600).map(\.identifier).sorted(),
                       ["fasting-start-2", "fasting-start-3", "fasting-start-4"])

        // Cancelled brings them back too.
        let active = try XCTUnwrap(tapped.active)
        let beforeCancel = tapped
        tapped.cancel(active)
        XCTAssertTrue(FastingStore.remindersChange(from: beforeCancel, to: tapped))
        XCTAssertEqual(ReminderScheduler.fastingRequests(for: tapped, now: monday).count, 3)
    }

    func testStartingAFastRefreshesRemindersEvenWithoutAGoalReminder() {
        var state = FastingState()
        state.isEnabled = true
        state.plannedWeekdays = [2]
        state.remindAtPlannedStart = true
        let idle = state
        state.start(at: Date(timeIntervalSince1970: 1_792_000_000))
        XCTAssertTrue(FastingStore.remindersChange(from: idle, to: state))
        XCTAssertFalse(FastingStore.remindersChange(from: state, to: state))
        XCTAssertTrue(ReminderScheduler.fastingRequests(for: state, now: .now).isEmpty)
    }

    func testDiscardingAnActiveFastPreservesHistoryAndClearsItsGoalReminder() throws {
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 19)))
        var state = FastingState()
        state.isEnabled = true
        state.remindAtGoal = true
        state.start(at: start, calendar: calendar)
        state.end(at: start + 12 * 3600)
        let history = state.history
        let nextStart = start + 24 * 3600
        state.start(at: nextStart, calendar: calendar)
        let active = try XCTUnwrap(state.active)
        state.cancel(try XCTUnwrap(history.last).fast)
        XCTAssertEqual(state.active, active)
        XCTAssertNotNil(state.goalReminderDate(after: nextStart))

        state.cancel(active)

        XCTAssertNil(state.active)
        XCTAssertNil(state.goalReminderDate(after: nextStart))
        XCTAssertEqual(state.history, history)
        XCTAssertEqual(state.completedThisWeek(at: nextStart + 12 * 3600, calendar: calendar), 1)
    }

    func testManualTimesUseActualWeekdayAndUpdateGoalAndWeeklyCount() throws {
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 20)))
        let goal = monday + 10 * 3600
        var state = FastingState()
        state.isEnabled = true
        state.remindAtGoal = true
        state.plannedWeekdays = [2]
        state.setDuration(10, on: 2)

        XCTAssertTrue(state.log(.start(monday), now: monday + 5 * 3600, calendar: calendar))
        let active = try XCTUnwrap(state.active)
        XCTAssertEqual(active.goalHours, 10)
        XCTAssertEqual(state.goalReminderDate(after: monday + 5 * 3600), goal)
        XCTAssertTrue(state.log(.end(active, goal), now: goal + 2 * 3600, calendar: calendar))
        XCTAssertEqual(state.history.last?.endedAt, goal)
        XCTAssertNil(state.goalReminderDate(after: monday))
        XCTAssertEqual(state.completedThisWeek(at: goal + 2 * 3600, calendar: calendar), 1)
    }

    func testManualHistoryStaysOrderedAndRejectsInvalidOrOverlappingTimes() throws {
        let now = Date(timeIntervalSince1970: 1_792_000_000)
        let recentStart = now - 14 * 3600
        let recentEnd = now - 3600
        let earlierStart = now - 30 * 3600
        let earlierEnd = now - 18 * 3600
        var state = FastingState()
        state.isEnabled = true

        XCTAssertTrue(state.log(.completed(start: recentStart, end: recentEnd), now: now))
        XCTAssertTrue(state.log(.completed(start: earlierStart, end: earlierEnd), now: now))
        XCTAssertEqual(state.history.map(\.endedAt), [earlierEnd, recentEnd])
        XCTAssertTrue(state.history.allSatisfy(\.metGoal))
        XCTAssertFalse(state.log(.completed(start: earlierStart, end: recentEnd), now: now))
        XCTAssertFalse(state.log(.completed(start: recentEnd, end: recentStart), now: now))
        XCTAssertFalse(state.log(.completed(start: recentEnd, end: now + 1), now: now))
        XCTAssertFalse(state.log(.start(earlierStart), now: now))
        XCTAssertFalse(state.log(.start(now + 1), now: now))

        XCTAssertTrue(state.log(.start(recentEnd), now: now))
        let firstFast = try XCTUnwrap(state.active)
        XCTAssertFalse(state.log(.end(firstFast, recentEnd - 1), now: now))
        XCTAssertFalse(state.log(.end(firstFast, now + 1), now: now))
        XCTAssertTrue(state.log(.end(firstFast, now - 60), now: now))
        XCTAssertTrue(state.log(.start(now - 30), now: now))
        XCTAssertFalse(state.log(.end(firstFast, now), now: now))
        XCTAssertEqual(state.active?.startedAt, now - 30)
    }

    @MainActor
    func testWatchCommandsUseSharedTimerAndRejectStaleRevisions() throws {
        let suite = "FastingWatchTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 19)))
        let store = FastingStore(defaults: defaults)
        store.state.isEnabled = true
        store.state.plannedWeekdays = [2]
        store.state.setDuration(10, on: 2)
        let before = store.watchSnapshot(at: monday, calendar: calendar)
        let start = WatchFastingCommand(action: .start, revision: before.revision)
        XCTAssertTrue(store.apply(start, at: monday, calendar: calendar))
        XCTAssertFalse(store.apply(start, at: monday + 60, calendar: calendar))

        let reopened = FastingStore(defaults: defaults)
        let active = reopened.watchSnapshot(at: monday, calendar: calendar)
        XCTAssertEqual(active.startedAt, monday)
        XCTAssertEqual(active.goalDate, monday + 10 * 3600)
        XCTAssertEqual(active.activeProgress(at: monday + 5 * 3600), 0.5)
        let end = WatchFastingCommand(action: .end, revision: active.revision)
        XCTAssertTrue(reopened.apply(end, at: monday + 10 * 3600, calendar: calendar))
        XCTAssertFalse(reopened.apply(end, at: monday + 10 * 3600 + 60, calendar: calendar))
        let after = reopened.watchSnapshot(at: monday + 10 * 3600, calendar: calendar)
        XCTAssertNil(after.startedAt)
        XCTAssertEqual(after.completedCount(at: monday + 10 * 3600), 1)
        XCTAssertEqual(after.completedCount(at: monday + 7 * 24 * 3600), 0)

        let tuesday = monday + 24 * 3600
        XCTAssertTrue(reopened.apply(WatchFastingCommand(action: .start, revision: after.revision), at: tuesday, calendar: calendar))
        let stale = WatchFastingCommand(action: .cancel, revision: active.revision)
        XCTAssertFalse(reopened.apply(stale, at: tuesday, calendar: calendar))
        let current = reopened.watchSnapshot(at: tuesday, calendar: calendar)
        let cancel = WatchFastingCommand(action: .cancel, revision: current.revision)
        let decoded = try XCTUnwrap(WatchFastingCommand(message: cancel.message))
        XCTAssertTrue(reopened.apply(decoded, at: tuesday + 13 * 3600, calendar: calendar))
        XCTAssertFalse(reopened.apply(decoded, at: tuesday + 13 * 3600, calendar: calendar))
        let restored = FastingStore(defaults: defaults)
        XCTAssertNil(restored.state.active)
        XCTAssertEqual(restored.state.history.count, 1)
        XCTAssertEqual(restored.watchSnapshot(at: tuesday + 13 * 3600, calendar: calendar).completedThisWeek, 1)
    }

    func testWatchComplicationKeepsGoalAndWeekBoundaryInTimeline() throws {
        let now = Date(timeIntervalSince1970: 1_792_000_000)
        let start = now - 4 * 3600
        let goal = now + 4 * 3600
        let weekEnd = now + 3600
        let snapshot = WatchFastingSnapshot(revision: 1, isEnabled: true, startedAt: start, goalDate: goal,
                                            weeklyGoal: 2, completedThisWeek: 1,
                                            week: DateInterval(start: start, end: weekEnd))
        let suite = "FastingComplicationTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        snapshot.save(to: defaults)
        let restored = try XCTUnwrap(WatchFastingSnapshot.load(from: defaults))

        XCTAssertEqual(restored.complicationDates(startingAt: now),
                       [now, weekEnd, now + 2 * 3600, now + 3 * 3600, goal])
        XCTAssertEqual(restored.completedCount(at: weekEnd), 0)
        XCTAssertEqual(restored.activeProgress(at: goal), 1)
        XCTAssertEqual(restored.complicationDates(startingAt: goal), [goal])
    }

    @MainActor
    func testActiveAndFinishedFastSurviveReloadingStore() throws {
        let suite = "FastingTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date(timeIntervalSince1970: 1_792_000_000)
        let store = FastingStore(defaults: defaults)
        store.state.isEnabled = true
        store.state.start(at: now)

        let reopened = FastingStore(defaults: defaults)
        XCTAssertEqual(reopened.state.active?.startedAt, now)
        reopened.state.end(at: now + 12 * 3600)
        let ended = FastingStore(defaults: defaults)
        XCTAssertNil(ended.state.active)
        XCTAssertEqual(ended.state.history.last?.metGoal, true)
    }
}
