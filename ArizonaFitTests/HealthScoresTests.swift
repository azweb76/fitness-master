import XCTest
@testable import ArizonaFit

final class HealthScoresTests: XCTestCase {
    private let wake = Date(timeIntervalSince1970: 1_765_800_000)

    // MARK: Body battery

    func testMorningChargeFollowsReadiness() {
        XCTAssertEqual(BodyBattery.morningCharge(readiness: nil), 70)
        XCTAssertEqual(BodyBattery.morningCharge(readiness: Readiness(score: 50, level: .normal, factors: [])), 70)
        XCTAssertEqual(BodyBattery.morningCharge(readiness: Readiness(score: 100, level: .high, factors: [])), 100)
        XCTAssertEqual(BodyBattery.morningCharge(readiness: Readiness(score: 0, level: .low, factors: [])), 40)
    }

    func testAwakeDrainOnly() {
        let battery = BodyBattery.compute(readiness: nil, wake: wake, now: wake.addingTimeInterval(4 * 3600),
                                          activities: [], heartRate: [], restingHeartRate: 60, maxHeartRate: 180)
        XCTAssertEqual(battery.morningCharge, 70)
        XCTAssertEqual(battery.current, 60)          // 4 h × 2.5
        XCTAssertEqual(battery.drains.map(\.kind), [.awake])
        XCTAssertEqual(battery.timeline.first?.level, 70)
        XCTAssertEqual(battery.timeline.count, 17)    // every 15 min + now
    }

    func testHardWorkoutDrainsMoreThanEasy() {
        func battery(heartRate: Double) -> BodyBattery {
            let workout = BodyBattery.Activity(title: "Run", start: wake.addingTimeInterval(3600),
                                               end: wake.addingTimeInterval(3600 + 45 * 60), averageHeartRate: heartRate)
            return BodyBattery.compute(readiness: nil, wake: wake, now: wake.addingTimeInterval(3 * 3600),
                                       activities: [workout], heartRate: [], restingHeartRate: 60, maxHeartRate: 180)
        }
        let easy = battery(heartRate: 100), hard = battery(heartRate: 165)
        XCTAssertLessThan(hard.current, easy.current)
        XCTAssertEqual(hard.drains.first?.kind, .workout)
        // 45 min at 87.5% reserve: (0.1 + 0.875 × 0.5) × 45 ≈ 24.
        XCTAssertEqual(hard.drains.first?.amount, 24)
    }

    func testRaisedHeartRateOutsideWorkoutsDrains() {
        let samples = (0..<6).map { HeartRateSample(date: wake.addingTimeInterval(3600 + Double($0) * 300), bpm: 110) }
        let battery = BodyBattery.compute(readiness: nil, wake: wake, now: wake.addingTimeInterval(2 * 3600),
                                          activities: [], heartRate: samples, restingHeartRate: 60, maxHeartRate: 180)
        let raised = battery.drains.first { $0.kind == .raisedHeartRate }
        XCTAssertEqual(raised?.amount, 4)             // 30 min × 0.12
        // Readings during a workout are not counted twice.
        let workout = BodyBattery.Activity(title: "W", start: wake.addingTimeInterval(3500), end: wake.addingTimeInterval(5500), averageHeartRate: 110)
        let inWorkout = BodyBattery.compute(readiness: nil, wake: wake, now: wake.addingTimeInterval(2 * 3600),
                                            activities: [workout], heartRate: samples, restingHeartRate: 60, maxHeartRate: 180)
        XCTAssertNil(inWorkout.drains.first { $0.kind == .raisedHeartRate })
    }

    func testBatteryNeverBelowFloor() {
        let battery = BodyBattery.compute(readiness: Readiness(score: 0, level: .low, factors: []), wake: wake,
                                          now: wake.addingTimeInterval(20 * 3600), activities: [], heartRate: [],
                                          restingHeartRate: nil, maxHeartRate: nil)
        XCTAssertEqual(battery.current, 5)
        XCTAssertEqual(battery.level, .low)
    }

    // MARK: Health age

    func testFitnessAge() {
        XCTAssertEqual(HealthAge.fitnessAge(vo2Max: 46, sex: .male), 25, accuracy: 0.01)
        XCTAssertEqual(HealthAge.fitnessAge(vo2Max: 39, sex: .female), 25, accuracy: 0.01)
        XCTAssertGreaterThan(HealthAge.fitnessAge(vo2Max: 30, sex: .male), 60)
    }

    func testFitPersonIsYounger() {
        let inputs = HealthAge.Inputs(age: 50, sex: .male, vo2Max: 45, restingHeartRate: 52, hrv: 50,
                                      sleepHours: 7.6, dailySteps: 11_000, weeklyExerciseMinutes: 240,
                                      waistCm: 86, bodyFat: nil)
        let result = HealthAge.estimate(inputs)!
        XCTAssertLessThan(result.healthAge, 40)
        XCTAssertTrue(result.summary.contains("younger"))
        XCTAssertNil(result.biggestLever)
        XCTAssertEqual(result.factors.first?.kind, .vo2Max)
    }

    func testInactivePersonIsOlderWithLever() {
        let inputs = HealthAge.Inputs(age: 40, sex: .female, vo2Max: 26, restingHeartRate: 78, hrv: 25,
                                      sleepHours: 5.5, dailySteps: 3000, weeklyExerciseMinutes: 20,
                                      waistCm: nil, bodyFat: 0.38)
        let result = HealthAge.estimate(inputs)!
        XCTAssertGreaterThan(result.healthAge, 55)
        XCTAssertLessThanOrEqual(result.healthAge, 60)   // capped at 20 years
        XCTAssertEqual(result.biggestLever?.kind, .vo2Max)
    }

    func testNeedsTwoMeasures() {
        XCTAssertNil(HealthAge.estimate(HealthAge.Inputs(age: 40, restingHeartRate: 60)))
        XCTAssertNotNil(HealthAge.estimate(HealthAge.Inputs(age: 40, restingHeartRate: 60, sleepHours: 8)))
        XCTAssertNil(HealthAge.estimate(HealthAge.Inputs(age: 12, restingHeartRate: 60, sleepHours: 8)))
    }

    func testWaistShownInInches() {
        let result = HealthAge.estimate(HealthAge.Inputs(age: 40, sex: .male, restingHeartRate: 60,
                                                         waistCm: 91.44, imperial: true))!
        XCTAssertEqual(result.factors.first { $0.kind == .body }?.value, "36.0 in waist")
    }
}
