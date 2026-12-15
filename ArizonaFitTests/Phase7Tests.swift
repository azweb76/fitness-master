import XCTest
@testable import ArizonaFit

final class Phase7Tests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_765_800_000)

    private func sets(_ id: String, reps: [Int], target: Int, weight: Double?, rpe: Int? = nil) -> [LoggedSet] {
        reps.enumerated().map { index, count in
            LoggedSet(position: WorkoutPosition(block: 0, set: index), exerciseID: id, target: .reps(target),
                      result: SetResult(reps: count, weight: weight, rpe: rpe), skipped: false, startedAt: now, endedAt: now)
        }
    }

    // MARK: Smart progression

    func testWeightedProgression() {
        let squat = ExerciseLibrary.bundled.exercise(id: "goblet-squat")!
        let hit = sets("goblet-squat", reps: [10, 10, 10], target: 10, weight: 40)
        let up = ProgressionSuggestion.make(exercise: squat, lastSession: hit, plannedReps: 10, readiness: nil, units: .imperial)
        XCTAssertEqual(up.weight, 45)
        XCTAssertTrue(up.reason!.hasPrefix("+5 lb"))
        let tired = ProgressionSuggestion.make(exercise: squat, lastSession: hit, plannedReps: 10, readiness: .low, units: .imperial)
        XCTAssertEqual(tired.weight, 35)
        XCTAssertTrue(tired.reason!.contains("readiness is low"))
        let near = sets("goblet-squat", reps: [10, 9, 9], target: 10, weight: 40, rpe: 7)
        let fresh = ProgressionSuggestion.make(exercise: squat, lastSession: near, plannedReps: 10, readiness: .high, units: .imperial)
        XCTAssertEqual(fresh.weight, 45)
        XCTAssertNil(ProgressionSuggestion.make(exercise: squat, lastSession: [], plannedReps: 10, readiness: nil, units: .imperial).weight)
    }

    func testBodyweightProgression() {
        let pushUp = ExerciseLibrary.bundled.exercise(id: "push-up")!
        let beat = sets("push-up", reps: [14, 13, 12], target: 10, weight: nil)
        XCTAssertEqual(ProgressionSuggestion.make(exercise: pushUp, lastSession: beat, plannedReps: 10, readiness: nil, units: .metric).reps, 11)
        XCTAssertEqual(ProgressionSuggestion.make(exercise: pushUp, lastSession: beat, plannedReps: 10, readiness: .high, units: .metric).reps, 12)
        XCTAssertNil(ProgressionSuggestion.make(exercise: pushUp, lastSession: beat, plannedReps: 10, readiness: .low, units: .metric).reps)
        let close = sets("push-up", reps: [11, 10, 10], target: 10, weight: nil)
        XCTAssertNil(ProgressionSuggestion.make(exercise: pushUp, lastSession: close, plannedReps: 10, readiness: nil, units: .metric).reps)
    }

    // MARK: Bar speed

    func testBarSpeedFromSineMotion() {
        // Wrist moves 0.4 m up and down every 2 s: peak speed = A·ω = 0.2 · π ≈ 0.63 m/s.
        let amplitude = 0.2, omega = Double.pi
        let samples = (0..<2000).map { i -> BarSpeed.Sample in
            let t = Double(i) / 200
            return BarSpeed.Sample(time: t, acceleration: -amplitude * omega * omega * sin(omega * t))
        }
        // The counter fires on each upward crossing, near the fastest point of each cycle.
        let repTimes = (0..<5).map { 1.5 + Double($0) * 2 }
        let speeds = BarSpeed.peakVelocities(samples, repTimes: repTimes)
        XCTAssertEqual(speeds.count, 5)
        for speed in speeds.dropFirst() { XCTAssertEqual(speed, amplitude * omega, accuracy: 0.12) }
        XCTAssertEqual(BarSpeed.velocityLoss([0.8, 0.75, 0.6])!, 0.25, accuracy: 0.001)
        XCTAssertNil(BarSpeed.velocityLoss([0.8]))
    }

    // MARK: Diagnostics, sample data, widget snapshot

    func testDiagnosticLog() {
        let defaults = UserDefaults(suiteName: "phase7-\(UUID().uuidString)")!
        var log = DiagnosticLog(defaults: defaults)
        log.limit = 3
        for i in 1...5 { log.record("event \(i)", at: now) }
        XCTAssertEqual(log.lines.count, 3)
        XCTAssertTrue(log.lines.last!.hasSuffix("event 5"))
        let report = log.report(appVersion: "1.0", build: "7", device: "iPhone", system: "iOS 18", note: "Reps were off")
        XCTAssertTrue(report.contains("Reps were off"))
        XCTAssertTrue(report.contains("event 4"))
        log.clear()
        XCTAssertTrue(log.lines.isEmpty)
    }

    func testSampleDataFeedsInsights() {
        let workouts = SampleData.workouts(now: now)
        XCTAssertGreaterThan(workouts.count, 15)
        let trends = StrengthTrends(workouts: workouts).trends(minimumSessions: 3)
        XCTAssertFalse(trends.isEmpty)
        XCTAssertGreaterThan(trends.first { $0.exerciseID == "goblet-squat" }!.change!, 0)
        XCTAssertFalse(MuscleBalance(workouts: workouts).weeklyAverage(now: now).isEmpty)
        XCTAssertTrue(workouts.allSatisfy { $0.date < now })
    }

    func testWidgetSnapshotRoundTrip() {
        let defaults = UserDefaults(suiteName: "phase7w-\(UUID().uuidString)")!
        var snapshot = PhoneWidgetSnapshot.placeholder
        snapshot.updatedAt = now
        snapshot.save(defaults: defaults)
        let loaded = PhoneWidgetSnapshot.load(defaults: defaults)
        XCTAssertEqual(loaded, snapshot)
        XCTAssertEqual(loaded!.goalProgress, 0.6, accuracy: 0.001)
        XCTAssertEqual(loaded!.minutes(on: now.addingTimeInterval(2 * 86_400)), 0)
    }
}
