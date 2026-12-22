import XCTest
@testable import ArizonaFit

final class WaterGoalTests: XCTestCase {
    func testHydrationPaceUsesTheConfiguredWakingWindow() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Phoenix")!
        let day = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22)))
        let wake = day + 7 * 3600
        let hours = try XCTUnwrap(WakingHours(wakeMinute: 7 * 60, bedMinute: 23 * 60))
        let window = try XCTUnwrap(hours.window(at: wake + 4 * 3600, calendar: calendar))
        XCTAssertEqual(window.start, wake)
        XCTAssertEqual(WakingHours.expectedProgress(at: wake, in: window), 0)
        XCTAssertEqual(WakingHours.expectedProgress(at: wake + 4 * 3600, in: window), 0.25)
        XCTAssertEqual(WakingHours.expectedProgress(at: window.end + 60, in: window), 1)
        XCTAssertEqual(WakingHours(rawValue: hours.rawValue), hours)
        XCTAssertNil(WakingHours(rawValue: 0))
        XCTAssertNil(WakingHours(wakeMinute: 420, bedMinute: 420))
    }

    func testHydrationPaceContinuesAfterMidnightUntilBedtime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Phoenix")!
        let day = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22)))
        let hours = try XCTUnwrap(WakingHours(wakeMinute: 17 * 60, bedMinute: 1 * 60))
        let wake = day + 17 * 3600
        let midnight = day + 24 * 3600
        let window = try XCTUnwrap(hours.window(at: midnight, calendar: calendar))
        XCTAssertEqual(window.start, wake)
        XCTAssertEqual(window.end, midnight + 3600)
        XCTAssertEqual(WakingHours.expectedProgress(at: midnight, in: window), 0.875)
        XCTAssertEqual(hours.window(at: wake + 24 * 3600, calendar: calendar)?.start, wake + 24 * 3600)
    }

    func testUSQuickAddsConvertToMillilitersWithoutRounding() {
        XCTAssertEqual(UnitSystem.metric.waterPresets, [250, 500])
        XCTAssertEqual(UnitSystem.imperial.waterPresets, [8, 16])
        for ounces in UnitSystem.imperial.waterPresets {
            let milliliters = UnitSystem.imperial.waterMilliliters(fromDisplay: ounces)
            XCTAssertEqual(milliliters, ounces * 29.573_529_562_5, accuracy: 0.001)
            XCTAssertEqual(UnitSystem.metric.displayWater(milliliters: milliliters), milliliters)
            XCTAssertEqual(UnitSystem.imperial.displayWater(milliliters: milliliters), ounces, accuracy: 0.0001)
        }
    }

    func testExistingGoalRoundTripsThroughBothEditors() {
        for milliliters in [1, 1234, 2100] {
            for units in UnitSystem.allCases {
                let display = WaterGoal.editorAmount(milliliters: milliliters, units: units)
                XCTAssertEqual(WaterGoal.milliliters(input: display, reference: milliliters, units: units), milliliters)
            }
        }
        XCTAssertEqual(WaterGoal.milliliters(input: 100, reference: 1234, units: .imperial), 2957)
        XCTAssertEqual(WaterGoal.milliliters(input: 1800, reference: 1234, units: .metric), 1800)
    }

    func testEstimateIsTheSamePhysicalGoalInEitherSystem() throws {
        let goal = try XCTUnwrap(WaterGoal.estimate(weightKg: 70))
        XCTAssertEqual(goal, 2100)
        XCTAssertEqual(WaterGoal.editorAmount(milliliters: goal, units: .metric), 2100)
        XCTAssertEqual(WaterGoal.editorAmount(milliliters: goal, units: .imperial), 71)
        XCTAssertEqual(WaterGoal.milliliters(input: 71, reference: goal, units: .imperial), goal)
    }

    func testMissingAndInvalidValuesCannotMakeAGoal() {
        for weight in [nil, 0, -70, .infinity, .nan, .greatestFiniteMagnitude] as [Double?] {
            XCTAssertNil(WaterGoal.estimate(weightKg: weight))
            XCTAssertNil(WaterGoal.milliliters(input: weight, reference: 0, units: .imperial))
        }
    }
}
