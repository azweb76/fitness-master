import XCTest
@testable import ArizonaFit

final class HeatAdviceTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Phoenix")!
        return calendar
    }()

    private func date(hour: Int, day: Int = 15) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 7, day: day, hour: hour))!
    }

    private func celsius(fahrenheit: Double) -> Double { (fahrenheit - 32) * 5 / 9 }

    /// Hourly forecast from `start` with the given feels-like temperatures in °F.
    private func hourly(from start: Date, fahrenheit: [Double]) -> [HourlyWeather] {
        fahrenheit.enumerated().map { index, value in
            HourlyWeather(date: start.addingTimeInterval(Double(index) * 3600),
                          apparentCelsius: celsius(fahrenheit: value), uvIndex: 5)
        }
    }

    func testLevelsFollowHeatIndexBands() {
        XCTAssertEqual(HeatLevel.level(apparentCelsius: celsius(fahrenheit: 75)), .comfortable)
        XCTAssertEqual(HeatLevel.level(apparentCelsius: celsius(fahrenheit: 85)), .caution)
        XCTAssertEqual(HeatLevel.level(apparentCelsius: celsius(fahrenheit: 95)), .extremeCaution)
        XCTAssertEqual(HeatLevel.level(apparentCelsius: celsius(fahrenheit: 110)), .danger)
        XCTAssertNil(HeatLevel.comfortable.waterReminderMinutes)
        XCTAssertEqual(HeatLevel.caution.waterReminderMinutes, 20)
        XCTAssertEqual(HeatLevel.danger.waterReminderMinutes, 15)
    }

    func testSummerAfternoonSuggestsIndoorsAndTheMorning() throws {
        let now = date(hour: 15)
        // 3 PM to 2 PM the next day: hot into the night, cooler from 5 AM.
        let temps: [Double] = [112, 112, 110, 106, 102, 98, 95, 93, 91, 90, 90, 89, 88, 87, 85, 79, 78, 80, 86, 92, 98, 104, 108, 110]
        let weather = WeatherSnapshot(date: now, temperatureCelsius: celsius(fahrenheit: 108),
                                      apparentCelsius: celsius(fahrenheit: 112), uvIndex: 10,
                                      hourly: hourly(from: now, fahrenheit: temps))
        let advice = HeatAdvice.make(weather: weather, now: now, calendar: calendar)
        XCTAssertEqual(advice.level, .danger)
        XCTAssertEqual(advice.suggestion, .moveIndoors)
        XCTAssertTrue(advice.isWorthShowing)
        let window = try XCTUnwrap(advice.coolerWindow)
        XCTAssertEqual(window.level, .comfortable)
        // 6 AM and 7 AM are comfortable (79°F and 78°F); 5 AM is 85°F and 8 AM is 80°F.
        XCTAssertEqual(window.start, date(hour: 6, day: 16))
        XCTAssertEqual(window.end, date(hour: 8, day: 16))
        XCTAssertEqual(HeatAdvice.fahrenheit(window.apparentCelsius), 78, accuracy: 0.01)
    }

    func testLateNightHoursAreLeftOut() throws {
        let now = date(hour: 20)
        // 8 PM 95°F, then 82°F at 10 PM and 11 PM (too late), 79°F from midnight (too early), 88°F at 5 AM.
        let temps: [Double] = [95, 93, 82, 82, 79, 79, 79, 79, 79, 88]
        let weather = WeatherSnapshot(date: now, temperatureCelsius: celsius(fahrenheit: 95),
                                      apparentCelsius: celsius(fahrenheit: 95), uvIndex: 0,
                                      hourly: hourly(from: now, fahrenheit: temps))
        let advice = HeatAdvice.make(weather: weather, now: now, calendar: calendar)
        XCTAssertEqual(advice.suggestion, .goCoolerOrIndoors)
        let window = try XCTUnwrap(advice.coolerWindow)
        XCTAssertEqual(window.level, .caution)
        XCTAssertEqual(window.start, date(hour: 5, day: 16))
    }

    func testComfortableNeedsNoWindow() {
        let now = date(hour: 7)
        let weather = WeatherSnapshot(date: now, temperatureCelsius: 20, apparentCelsius: 20, uvIndex: 3,
                                      hourly: hourly(from: now, fahrenheit: [68, 72, 79, 85]))
        let advice = HeatAdvice.make(weather: weather, now: now, calendar: calendar)
        XCTAssertEqual(advice.level, .comfortable)
        XCTAssertEqual(advice.suggestion, .goNow)
        XCTAssertNil(advice.coolerWindow)
        XCTAssertFalse(advice.isWorthShowing)
    }

    func testTemperatureText() {
        XCTAssertEqual(HeatAdvice.temperature(40, units: .imperial), "104°F")
        XCTAssertEqual(HeatAdvice.temperature(40, units: .metric), "40°C")
    }

    func testIndoorPlanSwapsWalksAndRuns() {
        let plan = QuickWorkouts.all(equipment: []).first { $0.title.hasPrefix("Run / walk") }!
        XCTAssertTrue(OutdoorCardio.isOutdoor(plan))

        let home = OutdoorCardio.indoorPlan(plan, equipment: [.dumbbells])
        XCTAssertFalse(OutdoorCardio.isOutdoor(home))
        XCTAssertEqual(home.blocks.map(\.exerciseID), [OutdoorCardio.indoorWalk, OutdoorCardio.jogInPlace, OutdoorCardio.indoorWalk])
        XCTAssertEqual(home.blocks.map(\.sets), plan.blocks.map(\.sets))

        let homeTreadmill = OutdoorCardio.indoorPlan(plan, equipment: [.treadmill])
        XCTAssertEqual(homeTreadmill.blocks.map(\.exerciseID), [OutdoorCardio.treadmillWalk, OutdoorCardio.treadmillRun, OutdoorCardio.treadmillWalk])
        XCTAssertEqual(OutdoorCardio.indoorPlan(plan, equipment: [.gym]).blocks, home.blocks)
        for block in home.blocks + homeTreadmill.blocks {
            XCTAssertNotNil(ExerciseLibrary.bundled.exercise(id: block.exerciseID), block.exerciseID)
        }
    }

    func testActiveSecondsSkipsPauses() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Walk", blocks: [
            PlannedBlock(ExerciseLibrary.ID.briskWalk, sets: [PlannedSet(.duration(seconds: 1800))]),
        ]))
        XCTAssertEqual(engine.activeSeconds(at: start), 0)
        engine.start(at: start)
        engine.pause(at: start.addingTimeInterval(600))
        XCTAssertEqual(engine.activeSeconds(at: start.addingTimeInterval(900)), 600)
        engine.resume(at: start.addingTimeInterval(900))
        XCTAssertEqual(engine.activeSeconds(at: start.addingTimeInterval(1200)), 900)
    }
}
