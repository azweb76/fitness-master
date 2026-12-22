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
        state.end(at: tuesday + 12 * 3600)
        XCTAssertEqual(state.completedThisWeek(at: tuesday + 12 * 3600, calendar: calendar), 1)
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

        let requests = ReminderScheduler.fastingRequests(for: state, now: now)
        XCTAssertEqual(requests.count, 3)
        let starts = requests.compactMap { $0.trigger as? UNCalendarNotificationTrigger }.filter(\.repeats)
        XCTAssertEqual(starts.compactMap { $0.dateComponents.weekday }, [2, 5])
        XCTAssertEqual(starts.map { $0.dateComponents.hour }, [19, 19])

        let goal = try XCTUnwrap(requests.last)
        let trigger = try XCTUnwrap(goal.trigger as? UNCalendarNotificationTrigger)
        XCTAssertFalse(trigger.repeats)
        XCTAssertEqual(calendar.date(from: trigger.dateComponents), now + 12 * 3600)
        XCTAssertEqual(ReminderScheduler.fastingRequest(for: goal.identifier, action: UNNotificationDefaultActionIdentifier),
                       .showToday)
        XCTAssertEqual(ReminderScheduler.fastingRequests(for: state, now: now + 12 * 3600).count, 2)
        state.end(at: now + 3600)
        XCTAssertEqual(ReminderScheduler.fastingRequests(for: state, now: now + 3600).count, 2)
        state.isEnabled = false
        XCTAssertTrue(ReminderScheduler.fastingRequests(for: state, now: now + 3600).isEmpty)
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
