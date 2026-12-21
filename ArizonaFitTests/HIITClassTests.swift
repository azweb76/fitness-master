import XCTest
import HealthKit
@testable import ArizonaFit

final class HIITClassTests: XCTestCase {
    private let library = ExerciseLibrary.bundled

    func testLengthsMatchAndEverythingIsDoableAtHome() {
        for equipment: Set<Equipment> in [[], [.dumbbells], [.dumbbells, .kettlebell, .bands], Set(Equipment.inventoryOptions)] {
            for focus in HIITClass.Focus.allCases {
                for minutes in HIITClass.lengths {
                    let plan = HIITClass.make(focus: focus, minutes: minutes, equipment: equipment, seed: 7)
                    let estimate = WorkoutEstimate.seconds(for: plan) / 60
                    XCTAssertEqual(estimate, Double(minutes), accuracy: 4, "\(focus) \(minutes) min")
                    for block in plan.blocks {
                        let exercise = library.exercise(id: block.exerciseID)
                        XCTAssertNotNil(exercise, block.exerciseID)
                        XCTAssertTrue(exercise?.isAvailable(with: equipment) == true, "\(block.exerciseID) with \(equipment)")
                    }
                }
            }
        }
    }

    func testStationsAndOrder() {
        let plan = HIITClass.make(focus: .totalBody, minutes: 45, equipment: [.dumbbells], seed: 3)
        var labels: [String] = []
        for label in plan.blocks.compactMap(\.label) where labels.last != label { labels.append(label) }
        XCTAssertEqual(labels, ["Cardio 1", "Floor 1", "Cardio 2", "Floor 2", "Finisher"])
        XCTAssertEqual(plan.blocks.first?.section, .warmUp)
        XCTAssertEqual(plan.blocks.last?.section, .coolDown)
        // A floor station is three moves, three rounds, all different moves.
        let floor = plan.blocks.filter { $0.label == "Floor 1" }
        XCTAssertEqual(floor.count, 9)
        XCTAssertEqual(Set(floor.map(\.exerciseID)).count, 3)
        // The two floor stations don't repeat a move.
        let floor2 = Set(plan.blocks.filter { $0.label == "Floor 2" }.map(\.exerciseID))
        XCTAssertTrue(floor2.isDisjoint(with: Set(floor.map(\.exerciseID))))

        let short = HIITClass.make(focus: .totalBody, minutes: 30, equipment: [], seed: 3)
        var shortLabels: [String] = []
        for label in short.blocks.compactMap(\.label) where shortLabels.last != label { shortLabels.append(label) }
        XCTAssertEqual(shortLabels, ["Cardio 1", "Floor 1", "Cardio 2", "Finisher"])
    }

    func testSameDaySameClassAndTheFocusRotates() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Phoenix")!
        let morning = calendar.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 6))!
        let evening = calendar.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 20))!
        XCTAssertEqual(HIITClass.focus(for: morning, calendar: calendar), HIITClass.focus(for: evening, calendar: calendar))
        let a = HIITClass.make(focus: .power, minutes: 45, equipment: [], seed: HIITClass.seed(for: morning, calendar: calendar))
        let b = HIITClass.make(focus: .power, minutes: 45, equipment: [], seed: HIITClass.seed(for: evening, calendar: calendar))
        XCTAssertEqual(a.blocks, b.blocks)

        let focuses = (0..<4).map { offset in
            HIITClass.focus(for: calendar.date(byAdding: .day, value: offset, to: morning)!, calendar: calendar)
        }
        XCTAssertEqual(Set(focuses).count, 4)
    }

    func testCoachAnnouncesEachStationOnce() {
        let plan = HIITClass.make(focus: .totalBody, minutes: 30, equipment: [], seed: 1)
        let t0 = Date(timeIntervalSince1970: 5_000_000)
        var engine = WorkoutEngine(plan: plan)
        var coach = CoachTracker()
        engine.start(at: t0)
        var stations: [String] = []
        var clock = t0
        while !engine.isFinished, clock < t0.addingTimeInterval(3 * 3600) {
            for cue in coach.cues(engine: engine, now: clock) {
                if case .station(let name) = cue { stations.append(name) }
            }
            clock = clock.addingTimeInterval(1)
            engine.tick(now: clock)
        }
        XCTAssertTrue(engine.isFinished)
        XCTAssertEqual(stations, ["Cardio 1", "Floor 1", "Cardio 2", "Finisher"])
    }

    @MainActor func testSavesToHealthAsHIIT() {
        XCTAssertEqual(SessionKind.hiit.title, "HIIT class")
        XCTAssertEqual(HealthService.activityType(for: .hiit), .highIntensityIntervalTraining)
    }
}
