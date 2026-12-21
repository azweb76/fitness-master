import XCTest
@testable import ArizonaFit

final class InsightsTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        return c
    }()
    private let now = Date(timeIntervalSince1970: 1_765_800_000)   // Dec 2025, a Monday-ish reference

    private func set(_ exercise: String, reps: Int, weight: Double? = nil, at date: Date, index: Int = 0) -> LoggedSet {
        LoggedSet(position: WorkoutPosition(block: 0, set: index), exerciseID: exercise, target: .reps(reps),
                  result: SetResult(reps: reps, weight: weight), skipped: false,
                  startedAt: date, endedAt: date.addingTimeInterval(40))
    }

    private func workout(daysAgo: Double, hour: Int = 18, sets: [(String, Int, Double?)]) -> CompletedWorkout {
        let day = calendar.startOfDay(for: now.addingTimeInterval(-daysAgo * 86_400))
        let date = day.addingTimeInterval(Double(hour) * 3600)
        let log = sets.enumerated().map { set($0.element.0, reps: $0.element.1, weight: $0.element.2, at: date, index: $0.offset) }
        let volume = sets.reduce(0) { $0 + Double($1.1) * ($1.2 ?? 0) }
        return CompletedWorkout(title: "W", summary: WorkoutSummary(startedAt: date, endedAt: date.addingTimeInterval(1800),
                                                                    activeSeconds: 1800, completedSets: sets.count,
                                                                    skippedSets: 0, volume: volume, endedEarly: false),
                                log: log)
    }

    // MARK: Strength

    func testOneRepMax() {
        XCTAssertEqual(OneRepMax.estimate(weight: 100, reps: 1), 100)
        XCTAssertEqual(OneRepMax.estimate(weight: 100, reps: 10)!, 133.33, accuracy: 0.01)
        XCTAssertNil(OneRepMax.estimate(weight: 100, reps: 20))
        XCTAssertNil(OneRepMax.estimate(weight: 0, reps: 5))
    }

    func testTrendsAndRecords() {
        let workouts = [
            workout(daysAgo: 14, sets: [("goblet-squat", 10, 40), ("push-up", 12, nil)]),
            workout(daysAgo: 7, sets: [("goblet-squat", 10, 45), ("push-up", 15, nil)]),
            workout(daysAgo: 1, sets: [("goblet-squat", 8, 55), ("goblet-squat", 10, 45), ("push-up", 14, nil)]),
        ]
        let trends = StrengthTrends(workouts: workouts, calendar: calendar)
        let squat = trends.trends().first { $0.exerciseID == "goblet-squat" }!
        XCTAssertEqual(squat.points.count, 3)
        XCTAssertEqual(squat.latest!.best, 55 * (1 + 8.0 / 30), accuracy: 0.01)
        XCTAssertEqual(squat.latest!.volume, 8 * 55 + 10 * 45)
        XCTAssertGreaterThan(squat.change!, 0)
        let pushUp = trends.trends().first { $0.exerciseID == "push-up" }!
        XCTAssertEqual(pushUp.latest!.best, 14)

        let records = trends.personalRecords(from: now.addingTimeInterval(-3 * 86_400), to: now)
        XCTAssertEqual(records.map(\.exerciseID), ["goblet-squat"])
    }

    func testPlateau() {
        let workouts = [
            workout(daysAgo: 40, sets: [("goblet-squat", 10, 50)]),
            workout(daysAgo: 33, sets: [("goblet-squat", 10, 45)]),
            workout(daysAgo: 26, sets: [("goblet-squat", 10, 45)]),
            workout(daysAgo: 19, sets: [("goblet-squat", 9, 45)]),
            workout(daysAgo: 12, sets: [("goblet-squat", 10, 45)]),
        ]
        let plateaus = StrengthTrends(workouts: workouts, calendar: calendar).plateaus(sessions: 4, now: now)
        XCTAssertEqual(plateaus.map(\.exerciseID), ["goblet-squat"])
        XCTAssertEqual(plateaus.first?.sessions, 4)

        let improving = workouts + [workout(daysAgo: 5, sets: [("goblet-squat", 10, 55)])]
        XCTAssertTrue(StrengthTrends(workouts: improving, calendar: calendar).plateaus(sessions: 4, now: now).isEmpty)
    }

    // MARK: Muscle balance

    func testMuscleBalance() {
        let workouts = (0..<4).map { week in
            workout(daysAgo: Double(week * 7 + 1), sets: Array(repeating: ("push-up", 10, nil), count: 8)
                    + Array(repeating: ("goblet-squat", 10, 40), count: 2))
        }
        let balance = MuscleBalance(workouts: workouts)
        let average = balance.weeklyAverage(weeks: 4, now: now)
        XCTAssertEqual(average[.chest] ?? 0, 8, accuracy: 0.001)
        XCTAssertEqual(average[.quads] ?? 0, 2, accuracy: 0.001)
        XCTAssertTrue(balance.underTrained(now: now).contains(.hamstrings))
        XCTAssertFalse(balance.underTrained(now: now).contains(.chest))
        XCTAssertTrue(balance.imbalances(now: now).contains { $0.strong == .chest && $0.weak == .upperBack })
        XCTAssertEqual(MuscleBalance.heat(16), 1)
    }

    func testEveryStrengthExerciseHasMuscles() {
        for exercise in ExerciseLibrary.bundled.exercises where exercise.kind == .strength {
            XCTAssertFalse(MuscleMap.muscles(for: exercise).isEmpty, exercise.id)
        }
    }

    // MARK: Readiness

    func testReadiness() {
        let history = (1...14).map { RecoveryDay(day: now.addingTimeInterval(-Double($0) * 86_400), hrv: 50, restingHeartRate: 60, sleepHours: 7) }
        let great = Readiness.score(today: RecoveryDay(day: now, hrv: 65, restingHeartRate: 55, sleepHours: 8.5), history: history)!
        XCTAssertEqual(great.level, .high)
        let poor = Readiness.score(today: RecoveryDay(day: now, hrv: 35, restingHeartRate: 68, sleepHours: 5), history: history)!
        XCTAssertEqual(poor.level, .low)
        let usual = Readiness.score(today: RecoveryDay(day: now, hrv: 50, restingHeartRate: 60, sleepHours: 7), history: history)!
        XCTAssertEqual(usual.level, .normal)
        XCTAssertEqual(usual.factors.count, 3)
        XCTAssertNil(Readiness.score(today: RecoveryDay(day: now), history: history))
        // Sleep alone still gives a score.
        XCTAssertNotNil(Readiness.score(today: RecoveryDay(day: now, sleepHours: 8), history: []))
    }

    // MARK: Heart rate

    func testZonesAndRecovery() {
        let start = now
        // 5 minutes at 150 bpm (zone 4 for max 180), then a set ends and HR falls to 120 within a minute.
        var samples = (0..<60).map { HeartRateSample(date: start.addingTimeInterval(Double($0) * 5), bpm: 150) }
        let setEnd = start.addingTimeInterval(295)
        samples += (1...20).map { HeartRateSample(date: setEnd.addingTimeInterval(Double($0) * 5), bpm: 150 - Double($0) * 3) }
        let zones = HeartRateAnalysis.timeInZones(samples, maxHeartRate: 180)
        XCTAssertEqual(zones[4] ?? 0, 310, accuracy: 10)   // the 5 min plus the first seconds of recovery
        let recovery = HeartRateAnalysis.recovery(samples, effortEnds: [setEnd])!
        XCTAssertGreaterThanOrEqual(recovery, 30)
        XCTAssertNotNil(HeartRateSummary(samples: samples, maxHeartRate: 180, setEnds: [setEnd]))
        XCTAssertNil(HeartRateSummary(samples: samples, maxHeartRate: nil, setEnds: []))
    }

    // MARK: Rep quality

    func testRepQuality() {
        let steady = RepQuality(repTimes: (1...10).map { Double($0) * 2 })!
        XCTAssertEqual(steady.averageRepSeconds, 2, accuracy: 0.001)
        XCTAssertEqual(steady.slowdown, 0, accuracy: 0.001)
        var t = 0.0
        let grinding = RepQuality(repTimes: (0..<10).map { i -> Double in t += 2 + Double(i) * 0.3; return t })!
        XCTAssertGreaterThan(grinding.slowdown, 0.35)
        XCTAssertTrue(grinding.summary.contains("slowed"))
        XCTAssertNil(RepQuality(repTimes: [1, 2, 3]))
    }

    // MARK: Cardio and body

    func testCardioEfficiency() {
        let runs = (0..<8).map { i in
            ExternalWorkout(id: UUID(), activityName: "Running", symbol: "figure.run", sourceName: "Workout",
                            startDate: now.addingTimeInterval(Double(i - 8) * 7 * 86_400), endDate: now,
                            durationSeconds: 1800, distanceMeters: 5000, activeCalories: nil,
                            averageHeartRate: 160 - Double(i) * 2, isRun: true)
        }
        let points = CardioFitness.efficiency(runs)
        XCTAssertEqual(points.count, 8)
        XCTAssertGreaterThan(CardioFitness.efficiencyChange(points)!, 0)
        XCTAssertEqual(CardioFitness.vo2Rating(48, age: 30), "Good")
    }

    func testBodyComposition() {
        let measurements = [
            BodyMeasurement(kind: .bodyFat, date: now.addingTimeInterval(-60 * 86_400), value: 0.22),
            BodyMeasurement(kind: .bodyFat, date: now, value: 0.20),
            BodyMeasurement(kind: .leanMass, date: now.addingTimeInterval(-60 * 86_400), value: 60),
            BodyMeasurement(kind: .leanMass, date: now, value: 61),
        ]
        XCTAssertEqual(BodyComposition.summary(measurements: measurements, strengthChange: nil, since: now.addingTimeInterval(-90 * 86_400)),
                       "Recomposition: lean mass up and body fat down.")
        XCTAssertEqual(BodyMeasurement(kind: .weight, date: now, value: 80).formatted(units: .imperial), "176.4 lb")
        XCTAssertEqual(BodyMeasurement(kind: .bodyFat, date: now, value: 0.2).formatted(units: .metric), "20.0%")
        XCTAssertEqual(BodyComposition.relativeStrength(oneRepMax: 100, bodyweightKg: 80, units: .metric)!, 1.25, accuracy: 0.001)
    }

    // MARK: Correlations

    func testSleepCorrelation() {
        var workouts: [CompletedWorkout] = []
        var recovery: [Date: RecoveryDay] = [:]
        for i in 0..<10 {
            let wellRested = i.isMultiple(of: 2)
            let w = workout(daysAgo: Double(30 - i * 3), sets: [("goblet-squat", wellRested ? 12 : 10, 40)])
            workouts.append(w)
            let day = calendar.startOfDay(for: w.date)
            recovery[day] = RecoveryDay(day: day, sleepHours: wellRested ? 8 : 6)
        }
        let findings = Correlations(workouts: workouts, recovery: recovery, calendar: calendar).findings()
        let sleep = findings.first { $0.title == "Sleep" }
        XCTAssertNotNil(sleep)
        XCTAssertGreaterThan(sleep!.difference, 0)
        XCTAssertTrue(sleep!.detail.contains("Average performance"))
        XCTAssertTrue(sleep!.detail.contains("higher"))
    }

    // MARK: Weekly report and export

    func testWeeklyReport() {
        var data = TrainingData()
        data.profile.daysPerWeek = 3
        let lastWeek = calendar.date(byAdding: .weekOfYear, value: -1, to: now)!
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: lastWeek)!.start
        let daysBack = now.timeIntervalSince(weekStart) / 86_400
        data.workouts = [
            workout(daysAgo: daysBack + 7 - 1, sets: [("goblet-squat", 10, 40)]),             // week before
            workout(daysAgo: daysBack - 1, sets: [("goblet-squat", 10, 50), ("push-up", 10, nil)]),
            workout(daysAgo: daysBack - 3, sets: [("goblet-squat", 10, 50)]),
        ]
        let report = WeeklyReport.make(weekOf: lastWeek, data: data, calendar: calendar)!
        XCTAssertEqual(report.workouts, 2)
        XCTAssertEqual(report.workoutDays, 2)
        XCTAssertEqual(report.sets, 3)
        XCTAssertEqual(report.previousSets, 1)
        XCTAssertEqual(report.volumeChange!, 1000.0 / 400 - 1, accuracy: 0.001)
        XCTAssertEqual(report.records.count, 1)
        XCTAssertEqual(report.consistency, 2.0 / 3, accuracy: 0.001)
        XCTAssertFalse(report.focus.isEmpty)
        XCTAssertNil(WeeklyReport.make(weekOf: now.addingTimeInterval(-200 * 86_400), data: data, calendar: calendar))
    }

    func testExport() throws {
        var data = TrainingData()
        var w = workout(daysAgo: 1, sets: [("goblet-squat", 10, 40), ("push-up", 12, nil)])
        w.title = "Strength, A"
        data.workouts = [w]
        let csv = DataExport.setsCSV(data)
        let lines = csv.split(separator: "\n")
        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines[1].contains("\"Strength, A\""))
        XCTAssertTrue(lines[1].contains("Goblet squat"))
        XCTAssertEqual(DataExport.workoutsCSV(data).split(separator: "\n").count, 2)
        XCTAssertEqual(DataExport.escape("a\"b"), "\"a\"\"b\"")
        let json = try DataExport.json(data)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        XCTAssertEqual(try decoder.decode(TrainingData.self, from: json).workouts.count, 1)
    }

    func testOlderSavesStillDecode() throws {
        let result = SetResult(reps: 5, weight: 20)
        let decoded = try JSONDecoder().decode(SetResult.self, from: JSONEncoder().encode(result))
        XCTAssertNil(decoded.repTimes)
    }
}
