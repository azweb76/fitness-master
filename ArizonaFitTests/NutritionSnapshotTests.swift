import XCTest
@testable import ArizonaFit

final class NutritionSnapshotTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    func testLateWaterUsesConsumptionDayAndRepeatedUUIDCountsOnce() throws {
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 12)))
        let today = calendar.startOfDay(for: now)
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: today))
        XCTAssertEqual(today.timeIntervalSince(yesterday), 23 * 3600)
        let late = reading(yesterday, amount: 300, source: "HidrateSpark")
        let manual = reading(today.addingTimeInterval(-1), amount: 100, source: "Arizona Fit")
        let initial = NutritionSnapshot(now: now, calendar: calendar, readings: [.water: [manual]])
        let refreshed = NutritionSnapshot(now: now, calendar: calendar, readings: [.water: [late, manual, late,
            reading(today, amount: 250, source: "Arizona Fit"),
            reading(now.addingTimeInterval(60), amount: 900, source: "HidrateSpark")]])

        XCTAssertEqual(initial.total(.water, day: yesterday), 100)
        XCTAssertEqual(refreshed.total(.water, day: yesterday), 400)
        XCTAssertEqual(refreshed.total(.water, day: today), 250)
        XCTAssertEqual(refreshed.sources(.water, day: yesterday).map(\.name), ["Arizona Fit", "HidrateSpark"])
        XCTAssertEqual(NutritionSnapshot.waterDays(ending: now, calendar: calendar).prefix(2), [today, yesterday])
        XCTAssertNil(refreshed.total(.caffeine, day: today))
    }

    func testMacroWeeksUseLocalBoundariesAndKeepMissingValuesSeparate() throws {
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: 9)))
        let weeks = NutritionSnapshot.weeks(ending: now, calendar: calendar)
        let start = try XCTUnwrap(weeks.first)
        let snapshot = NutritionSnapshot(now: now, calendar: calendar, readings: [
            .protein: [reading(start, amount: 15), reading(start.addingTimeInterval(-1), amount: 25)],
            .carbohydrates: [reading(start, amount: 0)]
        ])
        XCTAssertEqual(weeks.count, 4)
        XCTAssertEqual(snapshot.weeklyTotal(.protein, starting: start), 15)
        XCTAssertEqual(snapshot.weeklyTotal(.protein, starting: weeks[1]), 25)
        XCTAssertEqual(snapshot.weeklyTotal(.carbohydrates, starting: start), 0)
        XCTAssertNil(snapshot.weeklyTotal(.carbohydrates, starting: weeks[1]))
        guard case .unavailable = snapshot.read(.water) else {
            return XCTFail("Missing read results should be unavailable")
        }
    }

    func testWaterWithinWakingDayKeepsEntriesAcrossMidnight() throws {
        let midnight = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22)))
        let wake = midnight - 6 * 3600
        let now = midnight + 3600
        let logged = reading(midnight - 300, amount: 250)
        let snapshot = NutritionSnapshot(now: now, calendar: calendar, readings: [.water: [
            reading(wake - 1, amount: 900), logged, logged,
            reading(midnight + 300, amount: 200), reading(now + 60, amount: 900)
        ]])

        XCTAssertEqual(snapshot.waterTotal(since: wake, through: now), 450)
        XCTAssertEqual(snapshot.total(.water, day: midnight), 200)
        XCTAssertNil(snapshot.waterTotal(since: now, through: now))
    }

    private func reading(_ date: Date, amount: Double, source: String = "Tracker") -> NutritionReading {
        NutritionReading(id: UUID(), date: date, amount: amount, sourceID: source, sourceName: source)
    }
}
