import Foundation
import XCTest
@testable import ArizonaFit

final class PowerGamesTests: XCTestCase {
    private func configuration(_ kind: GameKind, minutes: Int = 3, seed: UInt64 = 7) -> GameConfiguration {
        GameConfiguration(kind: kind, minutes: minutes, steadyWatts: 150, seed: seed)
    }

    /// Plays a game to the end with a rider who decides on watts from what the game shows.
    private func play<Game: PowerGame>(_ game: Game, limit: TimeInterval = 1_800,
                                       watts: (Game) -> Double) -> (game: Game, events: [GameEvent]) {
        var game = game, filter = PowerFilter(), events: [GameEvent] = []
        while !game.isOver, game.elapsed < limit {
            filter.step(1.0 / 30, latest: watts(game), age: 0)
            game.advance(1.0 / 30, input: GameInput(watts: filter.watts, strokeRate: 26))
            events += game.takeEvents()
        }
        return (game, events)
    }

    // MARK: Shared rules

    func testTheSameSeedAndEffortPlayTheSameGame() {
        for kind in GameKind.allCases {
            var first = GameFactory.make(configuration(kind)), second = GameFactory.make(configuration(kind))
            for _ in 0..<(60 * 40) { first.advance(1.0 / 60, input: GameInput(watts: 170, strokeRate: 25)) }
            // Half the frame rate, the same physics steps.
            for _ in 0..<(30 * 40) { second.advance(1.0 / 30, input: GameInput(watts: 170, strokeRate: 25)) }
            XCTAssertEqual(first.elapsed, second.elapsed, accuracy: 0.001, "\(kind)")
            XCTAssertEqual(first.result, second.result, "\(kind)")
            XCTAssertEqual(first.targetWatts, second.targetWatts, accuracy: 0.001, "\(kind)")
        }
    }

    func testEveryGameEndsAndReportsItOnceForAnyRider() {
        for kind in GameKind.allCases {
            for seed in UInt64(1)...12 {
                for watts in [120.0, 180, 420] {
                    var game = GameFactory.make(configuration(kind, seed: seed))
                    var events: [GameEvent] = []
                    while !game.isOver, game.elapsed < 1_800 {
                        game.advance(1.0 / 20, input: GameInput(watts: watts, strokeRate: 28))
                        events += game.takeEvents()
                    }
                    XCTAssertTrue(game.isOver, "\(kind) \(seed) \(watts)")
                    XCTAssertEqual(events.filter { $0 == .finished }.count, 1, "\(kind)")
                    let elapsed = game.elapsed
                    game.advance(1, input: GameInput(watts: 500))
                    XCTAssertEqual(game.elapsed, elapsed)
                }
            }
        }
    }

    func testStoppedMachineIsSafeInEveryGame() {
        for kind in GameKind.allCases {
            var game = GameFactory.make(configuration(kind))
            for _ in 0..<(60 * 30) { game.advance(1.0 / 60, input: GameInput(watts: 0)) }
            XCTAssertTrue(game.targetWatts.isFinite)
        }
    }

    func testPowerFilterFollowsReadingsAndStopsWithoutThem() {
        var filter = PowerFilter()
        for _ in 0..<120 { filter.step(1.0 / 60, latest: 200, age: 0.5) }
        XCTAssertEqual(filter.watts, 200, accuracy: 3)
        for _ in 0..<240 { filter.step(1.0 / 60, latest: 200, age: 4) }
        XCTAssertEqual(filter.watts, 0)
        filter.step(1, latest: -30, age: 0)
        XCTAssertEqual(filter.watts, 0)
    }

    /// A real rider takes time to speed up, and the monitor reports once a second, about a second late.
    func testEveryGameIsFairWithMonitorLag() {
        for kind in GameKind.allCases {
            for seed in UInt64(1)...8 {
                var game = GameFactory.make(configuration(kind, minutes: 5, seed: seed))
                var filter = PowerFilter(), legs = 0.0, history: [Double] = [], shown = 0.0, events: [GameEvent] = []
                while !game.isOver, game.elapsed < 1_200 {
                    let wanted = min(game.targetWatts * 1.05, 330)
                    legs += min(max((wanted - legs) * 1.5, -60), 60) / 30
                    history.append(legs)
                    if history.count % 30 == 0 { shown = history[max(history.count - 25, 0)] }
                    filter.step(1.0 / 30, latest: shown, age: 0.5)
                    game.advance(1.0 / 30, input: GameInput(watts: filter.watts, strokeRate: 27))
                    events += game.takeEvents()
                }
                let missed = events.filter { $0 == .missed }.count, collected = events.filter { $0 == .collected }.count
                XCTAssertFalse(events.contains(.lostLife), "\(kind) \(seed)")
                XCTAssertLessThanOrEqual(missed * 6, collected, "\(kind) \(seed)")
                XCTAssertNotNil(game.result)
            }
        }
    }

    // MARK: Gap jumper

    func testGapJumperNeedsTheSpeedItAsksFor() {
        for seed in UInt64(1)...20 {
            let strong = play(GapJumperGame(configuration: configuration(.gapJumper, seed: seed))) { $0.targetWatts * 1.15 }
            XCTAssertEqual(strong.game.lives, 3, "seed \(seed)")
            XCTAssertGreaterThan(strong.game.gapsCleared, 12)
            XCTAssertFalse(strong.events.contains(.lostLife))
        }
        let weak = play(GapJumperGame(configuration: configuration(.gapJumper))) { $0.targetWatts * 0.7 }
        XCTAssertEqual(weak.game.lives, 0)
        XCTAssertEqual(weak.events.filter { $0 == .lostLife }.count, 3)
    }

    func testGapJumperMixesEasyGapsWithBigJumps() {
        let game = play(GapJumperGame(configuration: configuration(.gapJumper, minutes: 5))) { $0.targetWatts * 1.2 }
        XCTAssertGreaterThan(game.events.filter { $0 == .escaped }.count, 3)
        XCTAssertGreaterThan(game.events.filter { $0 == .landed }.count, game.events.filter { $0 == .escaped }.count * 2)
    }

    // MARK: Hill climb

    func testHillCourseComesFromItsSeed() {
        let course = HillCourse(seed: 42, length: 1_800)
        XCTAssertEqual(course, HillCourse(seed: 42, length: 1_800))
        XCTAssertNotEqual(course, HillCourse(seed: 43, length: 1_800))
        for seed in UInt64(1)...40 {
            let course = HillCourse(seed: seed, length: 1_800)
            XCTAssertTrue(course.grades.allSatisfy { (-0.08...0.16).contains($0) })
            XCTAssertGreaterThanOrEqual(course.grades.max() ?? 0, 0.09, "a kicker")
            XCTAssertLessThan(course.grades.min() ?? 0, 0.013)
            XCTAssertGreaterThan(course.height(at: course.length), 10, "it goes up the mountain")
        }
    }

    func testHoldingTheTargetWattsKeepsCruisingSpeedAndEasingOffSlidesBack() {
        for grade in [-0.05, 0, 0.05, 0.12] {
            let hold = HillClimbGame.effort(grade: grade)
            XCTAssertEqual(HillClimbGame.speed(effort: hold, grade: grade), HillClimbGame.cruise, accuracy: 0.01)
        }
        XCTAssertLessThan(HillClimbGame.speed(effort: 0.2, grade: 0.12), -1)
        XCTAssertGreaterThan(HillClimbGame.speed(effort: 0.6, grade: 0.15), 0.5, "a tired rider still gets over a kicker")
        XCTAssertGreaterThan(HillClimbGame.effort(grade: 0.12), HillClimbGame.effort(grade: 0.04))
        XCTAssertGreaterThan(HillClimbGame.speed(effort: 0, grade: -0.05), 3)
        XCTAssertEqual(HillClimbGame.speed(effort: 20, grade: 0), 15, "a sprint far above a low steady power")
    }

    func testGhostRidesTheSameCourse() {
        let settings = configuration(.hillClimb)
        let steady = play(HillClimbGame(configuration: settings)) { $0.targetWatts }
        XCTAssertEqual(Double(steady.game.result ?? 0), 180, accuracy: 15)

        var book = GameBook()
        XCTAssertTrue(book.record(steady.game, at: Date(timeIntervalSince1970: 0)))
        var rematch = HillClimbGame(configuration: settings)
        rematch.ghost = book.course(matching: settings)?.ghost
        let faster = play(rematch) { $0.elapsed < 40 ? 60 : $0.targetWatts * 1.4 }
        XCTAssertTrue(faster.events.contains(.overtook))
        XCTAssertLessThan(faster.game.result ?? .max, steady.game.result ?? 0)
        XCTAssertEqual(steady.game.recording.distance(at: 10_000), steady.game.recording.distances.last)
    }

    // MARK: Rocket launch

    func testRingsNeedTheRightPower() {
        for seed in UInt64(1)...20 {
            let pilot = play(RocketLaunchGame(configuration: configuration(.rocketLaunch, seed: seed))) { $0.targetWatts }
            XCTAssertEqual(pilot.game.elapsed, 180, accuracy: 0.1, "seed \(seed)")
            let caught = pilot.events.filter { $0 == .collected }.count, missed = pilot.events.filter { $0 == .missed }.count
            XCTAssertGreaterThan(caught, missed * 4, "seed \(seed)")
        }
        let idle = play(RocketLaunchGame(configuration: configuration(.rocketLaunch))) { _ in 0 }
        XCTAssertEqual(idle.game.elapsed, RocketLaunchGame.tankSeconds, accuracy: 0.1)
        XCTAssertEqual(idle.game.ringsCaught, 0)
    }

    // MARK: Zombie chase

    func testStayingAboveTheTargetSurvivesTheNight() {
        for seed in UInt64(1)...20 {
            let runner = play(ZombieChaseGame(configuration: configuration(.zombieChase, seed: seed))) { $0.targetWatts * 1.12 }
            XCTAssertTrue(runner.game.survived)
            XCTAssertEqual(runner.game.hearts, 3, "seed \(seed)")
            XCTAssertGreaterThanOrEqual(runner.game.sprintersShaken, 2)
        }
    }

    func testSprintersCatchARiderWhoDoesNotSprint() {
        let cruiser = play(ZombieChaseGame(configuration: configuration(.zombieChase))) { $0.hordeEffort * $0.steadyWatts * 1.1 }
        XCTAssertEqual(cruiser.game.sprintersShaken, 0)
        XCTAssertLessThan(cruiser.game.hearts, 3)
        let slow = play(ZombieChaseGame(configuration: configuration(.zombieChase))) { _ in 70 }
        XCTAssertFalse(slow.game.survived)
        XCTAssertEqual(slow.game.hearts, 0)
    }

    // MARK: Longship

    func testHarderRowingWinsTheRace() {
        for seed in UInt64(1)...20 {
            let game = LongshipGame(configuration: configuration(.longship, seed: seed))
            let strong = play(game) { _ in 220 }.game
            XCTAssertEqual(strong.place, 1, "seed \(seed)")
            let weak = play(game) { _ in 90 }.game
            XCTAssertEqual(weak.place, 4, "seed \(seed)")
            XCTAssertLessThan(strong.result ?? .max, weak.result ?? 0)
        }
    }

    func testStrokeRateMovesTheOarsAndKeepsTheRhythm() {
        var inTime = LongshipGame(configuration: configuration(.longship)), rushed = inTime
        for _ in 0..<(60 * 60) {
            inTime.advance(1.0 / 60, input: GameInput(watts: 150, strokeRate: 24))
            rushed.advance(1.0 / 60, input: GameInput(watts: 150, strokeRate: 40))
        }
        XCTAssertEqual(inTime.strokes, 24, accuracy: 1)
        XCTAssertGreaterThan(inTime.distance, rushed.distance)
    }

    // MARK: Slalom

    func testSlalomGetsTwistierWithSpeedAndRewardsSteadyPower() {
        func averageTurn(_ watts: Double) -> Double {
            var game = SlalomGame(configuration: configuration(.slalom)), turns: [Double] = []
            var seen = Set<Int>()
            while !game.isOver {
                game.advance(1.0 / 30, input: GameInput(watts: watts, strokeRate: 30))
                for (from, to) in zip(game.gates, game.gates.dropFirst()) where to.index > 8 && seen.insert(to.index).inserted {
                    turns.append(abs(to.x - from.x))
                }
            }
            return turns.reduce(0, +) / Double(turns.count)
        }
        XCTAssertGreaterThan(averageTurn(250), averageTurn(90) + 1.5)

        for seed in UInt64(1)...20 {
            let game = SlalomGame(configuration: configuration(.slalom, seed: seed))
            let steady = play(game) { _ in 170 }.game
            XCTAssertLessThanOrEqual(steady.gatesMissed, 2, "seed \(seed)")
            XCTAssertGreaterThan(steady.gatesPassed, 60)
            // Sprint, then drop off: the twisty gates built at speed are too much.
            let surging = play(game) { Int($0.elapsed / 14) % 2 == 0 ? 330 : 60 }.game
            XCTAssertGreaterThan(surging.gatesMissed, 3, "seed \(seed)")
        }
    }

    // MARK: Workouts

    private func startedGame(at start: Date) -> WorkoutEngine {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Level 1", blocks: [
            PlannedBlock(RogueEchoMachine.bike.exerciseID, sets: [PlannedSet(.maxDuration)]),
        ]))
        engine.start(at: start)
        return engine
    }

    func testEveryGamePlayedIsAWorkoutWhateverItsLength() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let ridden = FitnessMachineSummary(distanceMeters: 12, peakPowerWatts: 140)
        XCTAssertNil(WorkoutEngine(plan: startedGame(at: start).plan).endingGame(at: start, on: .bike, totals: ridden, power: []))
        for machine in RogueEchoMachine.allCases {
            for seconds in [2.0, 45, 59, 60, 7_200] {
                let game = try XCTUnwrap(startedGame(at: start).endingGame(at: start + seconds, on: machine, totals: ridden, power: []))
                XCTAssertTrue(game.isPlayedGame, "\(seconds) s")
                XCTAssertEqual(game.summary?.activeSeconds, Int(seconds))
                XCTAssertEqual(game.log.first?.result?.durationSeconds, Int(seconds))
            }
        }
        let rowed = try XCTUnwrap(startedGame(at: start).endingGame(at: start + 30, on: .rower, totals: ridden, power: []))
        XCTAssertEqual(rowed.rogueMachineSummaries, [.rower: ridden])
        XCTAssertNil(rowed.indoorBikeSummary)
    }

    func testAGameNobodyRodeIsNotAWorkout() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for totals in [nil, FitnessMachineSummary(distanceMeters: 0, energyKilocalories: 0, peakPowerWatts: 0)] {
            XCTAssertEqual(startedGame(at: start).endingGame(at: start + 90, on: .bike, totals: totals, power: [])?.isPlayedGame, false)
        }
        XCTAssertFalse(startedGame(at: start).isPlayedGame)
    }

    func testAPausedGameEndsWhereItWasPaused() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let ridden = FitnessMachineSummary(peakPowerWatts: 140)
        var engine = startedGame(at: start)
        engine.pause(at: start + 20)
        engine.resume(at: start + 50)
        engine.pause(at: start + 70)
        let ended = try XCTUnwrap(engine.endingGame(at: start + 3_600, on: .ski, totals: ridden, power: []))
        XCTAssertEqual(ended.summary?.activeSeconds, 40)
        XCTAssertEqual(ended.summary?.endedAt, start + 70)
        XCTAssertEqual(ended.completedPauses, [DateInterval(start: start + 20, end: start + 50)])
        // The open game carries on, and ending an ended game changes nothing.
        XCTAssertFalse(engine.isFinished)
        XCTAssertEqual(ended.endingGame(at: start + 9_000, on: .ski, totals: nil, power: []), ended)

        let log = TrainingLog(workouts: [CompletedWorkout(kind: .cardio, title: "Level 1", summary: try XCTUnwrap(ended.summary), log: ended.log)])
        XCTAssertEqual(log.history.count, 1)
        XCTAssertEqual(log.minutes(on: start), 40.0 / 60, accuracy: 0.001)
        XCTAssertEqual(log.workoutDays.count, 1)
        XCTAssertEqual(log.streak(now: start + 100), 1)
    }

    // MARK: Results

    func testBookKeepsBestResultsAndRecentCourses() throws {
        var book = GameBook()
        let date = Date(timeIntervalSince1970: 0)
        let good = play(SlalomGame(configuration: configuration(.slalom))) { _ in 200 }.game
        let poor = play(SlalomGame(configuration: configuration(.slalom))) { _ in 60 }.game
        XCTAssertTrue(book.record(good, at: date))
        XCTAssertFalse(book.record(poor, at: date))
        XCTAssertEqual(book.best(for: good.configuration), good.result)
        XCTAssertNil(book.best(for: configuration(.slalom, minutes: 10)))

        for seed in UInt64(1)...14 {
            let ride = play(HillClimbGame(configuration: configuration(.hillClimb, seed: seed))) { _ in 300 }.game
            _ = book.record(ride, at: date + Double(seed))
        }
        XCTAssertEqual(book.courses.count, GameBook.savedCourseLimit)
        XCTAssertEqual(book.courses.first?.configuration.seed, 14)

        let unfinished = HillClimbGame(configuration: configuration(.hillClimb, seed: 99))
        XCTAssertFalse(book.record(unfinished, at: date))
        XCTAssertNil(book.course(matching: unfinished.configuration))

        book.setSteadyWatts(5_000, for: .bike)
        XCTAssertEqual(book.steadyWatts(for: .bike), 400)
        XCTAssertEqual(book.steadyWatts(for: .rower), 120)
        XCTAssertEqual(try JSONDecoder().decode(GameBook.self, from: JSONEncoder().encode(book)), book)
    }
}
