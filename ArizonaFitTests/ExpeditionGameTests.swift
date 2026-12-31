import Foundation
import XCTest
@testable import ArizonaFit

final class ExpeditionGameTests: XCTestCase {
    private let numbers = ExpeditionLevel.all.map(\.number)

    private func trip(_ level: Int, steadyWatts: Int = 150, on difficulty: ExpeditionDifficulty? = nil) -> ExpeditionGame {
        ExpeditionGame(configuration: GameConfiguration(kind: .expedition, steadyWatts: steadyWatts, seed: 1, level: level, difficulty: difficulty))
    }

    /// The first level on a machine from `level` on.
    private func trip(on machine: RogueEchoMachine, from level: Int = 1) -> ExpeditionGame {
        trip(ExpeditionLevel.all.first { $0.number >= level && $0.machine == machine }?.number ?? 1)
    }

    private func strokeRate(_ machine: RogueEchoMachine) -> Double? {
        switch machine {
        case .bike: nil
        case .rower: 25
        case .ski: 38
        }
    }

    /// Plays to the end with a person who picks watts from what the screen shows. Their legs and the monitor both take time.
    private func play(_ game: ExpeditionGame, limit: TimeInterval = 14_400, watts: (ExpeditionGame) -> Double) -> (game: ExpeditionGame, events: [GameEvent]) {
        var game = game, filter = PowerFilter(), legs = 0.0, shown = 0.0, frame = 0, history: [Double] = [], events: [GameEvent] = []
        while !game.isOver, game.elapsed < limit {
            legs += min(max((watts(game) - legs) * 1.5, -90), 90) / 30
            history.append(legs)
            // About one reading a second, most of a second old.
            if frame % 30 == 0 { shown = history[max(history.count - 25, 0)] }
            frame += 1
            filter.step(1.0 / 30, latest: shown, age: 0.5)
            game.advance(1.0 / 30, input: GameInput(watts: filter.watts, strokeRate: strokeRate(game.machine)))
            events += game.takeEvents()
        }
        return (game, events)
    }

    // MARK: Levels

    func testThirtySixLevelsEachLongerAndDifferent() {
        let levels = ExpeditionLevel.all
        XCTAssertEqual(levels.map(\.number), Array(1...36))
        XCTAssertEqual([1, 18, 36].map { ExpeditionLevel.level($0).metres }, [500, 3_800, 12_000])
        // Each step up is at least as long as an earlier one, give or take the rounding to 100 m.
        let steps = zip(levels, levels.dropFirst()).map { $1.metres - $0.metres }
        XCTAssertTrue(steps.allSatisfy { $0 >= 100 })
        XCTAssertTrue(zip(steps, steps.dropFirst()).allSatisfy { $1 >= $0 - 100 }, "\(steps)")
        XCTAssertGreaterThan(steps.suffix(5).reduce(0, +), steps.prefix(5).reduce(0, +) * 4)
        XCTAssertEqual(Set(levels.map { $0.slopes.map { "\($0.share):\($0.percent)" }.joined() }).count, levels.count)
        for level in levels {
            let course = level.course
            XCTAssertEqual(course.length, Double(level.metres))
            XCTAssertTrue(course.grades.allSatisfy { (-0.08...0.13).contains($0) })
            XCTAssertEqual(course.grade(at: 0), 0, accuracy: 0.001)
            XCTAssertEqual(course.grade(at: course.length), 0, accuracy: 0.01)
        }
    }

    func testEveryLandHasOneLevelOnEachMachineAndYouAlwaysSwitch() {
        let levels = ExpeditionLevel.all
        for (land, landscape) in Landscape.allCases.enumerated() {
            let stages = levels[(land * 3)..<(land * 3 + 3)]
            XCTAssertTrue(stages.allSatisfy { $0.landscape == landscape })
            XCTAssertEqual(Set(stages.map(\.machine)).count, 3, "\(landscape)")
        }
        for (first, second) in zip(levels, levels.dropFirst()) { XCTAssertNotEqual(first.machine, second.machine, "level \(second.number)") }
        XCTAssertEqual(trip(2).machine, levels[1].machine)
        XCTAssertEqual(trip(2).configuration.machine, levels[1].machine)
    }

    /// The level ends at its distance, however long that takes.
    func testALevelIsADistanceNotATime() {
        for level in [1, 2, 3] {
            for watts in [80.0, 150, 260] {
                let game = play(trip(level)) { _ in watts }.game
                XCTAssertTrue(game.isOver)
                XCTAssertEqual(game.distance, Double(ExpeditionLevel.level(level).metres))
                XCTAssertEqual(Double(game.result ?? 0), watts, accuracy: watts * 0.08)
            }
        }
    }

    func testChallengesNeverOverlapAndFitTheCourse() {
        for level in numbers {
            let game = trip(level)
            XCTAssertGreaterThanOrEqual(game.challenges.count, 2)
            XCTAssertGreaterThan(game.challenges[0].start, game.feel.cruise * 9, "level \(level): time to get going")
            for (first, second) in zip(game.challenges, game.challenges.dropFirst()) {
                XCTAssertGreaterThan(second.start, first.end + game.feel.cruise * 10, "level \(level)")
            }
            XCTAssertLessThan(game.challenges.last?.end ?? .infinity, game.course.length - 10, "level \(level)")
        }
    }

    // MARK: Play

    func testFollowingTheTargetEarnsEveryStarOnEveryLevel() {
        for level in numbers {
            let (game, events) = play(trip(level)) { $0.targetWatts * ($0.challenge?.kind == .lanterns ? 1 : 1.04) }
            XCTAssertEqual(game.stars, [.finish, .relics, .power], "level \(level): \(game.averageWatts) W, \(game.relics) relics")
            XCTAssertEqual(events.filter { $0 == .finished }.count, 1)
            XCTAssertEqual(events.filter { $0 == .collected }.count, game.challenges.count)
        }
    }

    /// Nobody holds a number exactly, and a rower's or skier's watts jump from pull to pull.
    func testUnsteadyWattsStillWinRelicsAtAnySteadyPower() {
        for machine in RogueEchoMachine.allCases {
            for steady in [60, 150, 300] {
                var random = GameRandom(seed: 5)
                var won = 0, total = 0
                for level in numbers where level % 4 == 0 && ExpeditionLevel.level(level).machine == machine {
                    let game = play(trip(level, steadyWatts: steady)) { game in
                        let aim = game.challenge.map { $0.kind == .lanterns ? 1.0 : 1.08 } ?? 1
                        return game.targetWatts * aim * random.value(0.85...1.15)
                    }.game
                    won += game.relics
                    total += game.challenges.count
                }
                XCTAssertGreaterThanOrEqual(won * 10, total * 9, "\(machine) at \(steady) W: \(won) of \(total)")
            }
        }
    }

    func testStarsNeedMoreThanCoasting() {
        for level in numbers {
            let easy = play(trip(level)) { _ in 90 }.game
            XCTAssertEqual(easy.stars, [.finish], "level \(level): \(easy.averageWatts) W, \(easy.relics)")
            XCTAssertLessThan(easy.elapsed, easy.course.length / easy.feel.cruise * 2.7, "an easy day still gets there: level \(level)")
            let steady = play(trip(level)) { _ in 150 }.game
            XCTAssertTrue(steady.stars.contains(.power), "level \(level)")
            XCTAssertFalse(steady.stars.contains(.relics), "sprints and chases need more: level \(level)")
        }
    }

    func testAverageTargetIsAnEffortYouCanHold() {
        for level in numbers {
            var total = 0.0, time = 0.0
            _ = play(trip(level)) { game in
                total += game.targetWatts
                time += 1
                return game.targetWatts
            }
            let average = total / time / 150
            XCTAssertTrue((0.85...1.15).contains(average), "level \(level): \(average)")
        }
    }

    func testCaughtRiderStumblesAndLosesTheRelic() {
        for machine in RogueEchoMachine.allCases {
            var game = trip(on: machine), wasSlowed = false, events: [GameEvent] = []
            while !game.isOver {
                game.advance(1.0 / 30, input: GameInput(watts: 120, strokeRate: strokeRate(machine)))
                events += game.takeEvents()
                if game.stumble > 0 { wasSlowed = true }
            }
            XCTAssertTrue(wasSlowed, "\(machine)")
            XCTAssertTrue(events.contains(.missed))
            XCTAssertFalse(game.stars.contains(.relics))
        }
    }

    // MARK: Difficulty

    func testHarderTripsAreTwoThreeAndFourTimesAsLong() {
        XCTAssertEqual(ExpeditionDifficulty.allCases.map { ExpeditionLevel.level(36, $0).metres }, [12_000, 24_000, 36_000, 48_000])
        for level in ExpeditionLevel.all {
            let easy = level.course
            for difficulty in ExpeditionDifficulty.allCases {
                let long = level.on(difficulty), course = long.course, name = "level \(level.number), \(difficulty)"
                XCTAssertEqual(long.metres, level.metres * difficulty.rawValue, name)
                XCTAssertEqual(course.length, Double(long.metres))
                XCTAssertEqual(long.stops.count, level.stops.count * difficulty.rawValue)
                XCTAssertEqual(course.grades.max() ?? 0, easy.grades.max() ?? 1, accuracy: 0.02, "no steeper: \(name)")
                XCTAssertEqual(course.grade(at: course.length), 0, accuracy: 0.01)
                XCTAssertEqual(Set(long.stops.map { "\($0.kind) \($0.effort)" }), Set(level.stops.map { "\($0.kind) \($0.effort)" }), "asks for the same watts: \(name)")
                XCTAssertEqual(long.on(.easy).stops, level.stops, "and back again")
            }
            XCTAssertEqual(level.on(.easy), level)
            XCTAssertNotEqual(level.on(.hard), level)
        }
        XCTAssertEqual(trip(1).course, trip(1, on: .easy).course)
    }

    func testLongTripsKeepTheirPace() {
        for level in numbers {
            for difficulty in ExpeditionDifficulty.allCases {
                let game = trip(level, on: difficulty), name = "level \(level), \(difficulty)"
                XCTAssertEqual(game.course.length, Double(ExpeditionLevel.level(level).metres * difficulty.rawValue))
                for (first, second) in zip(game.challenges, game.challenges.dropFirst()) {
                    XCTAssertGreaterThan(second.start, first.end + game.feel.cruise * 10, name)
                    // A long level is never a long wait for something to happen.
                    XCTAssertLessThan(second.start - first.end, game.feel.cruise * 195, name)
                }
                XCTAssertLessThan(game.challenges.last?.end ?? .infinity, game.course.length - 10, name)
            }
        }
    }

    /// A long trip can miss a few and still win the star. A short one can't.
    func testRelicStarForgivesAFewMissesOnLongTrips() {
        XCTAssertEqual([2, 4, 7, 9, 10, 14, 28, 84].map(ExpeditionGame.relicsNeeded), [2, 4, 7, 9, 9, 13, 26, 76])
    }

    func testEveryStarCanBeWonOnEveryDifficulty() {
        for level in numbers {
            // The longest trips take a while to play, so each level checks one of them, and only the last is the full 48 km.
            let difficulty: ExpeditionDifficulty = level <= 9 || level == 36 ? .legendary : level <= 18 ? .hard : .medium
            let game = play(trip(level, on: difficulty)) { $0.targetWatts * ($0.challenge?.kind == .lanterns ? 1 : 1.04) }.game
            XCTAssertEqual(game.stars, [.finish, .relics, .power], "level \(level), \(difficulty): \(game.averageWatts) W, \(game.relics) relics")
            XCTAssertEqual(game.distance, Double(ExpeditionLevel.level(level, difficulty).metres))
        }
    }

    // MARK: How each machine feels

    func testSkisGlideLongerThanABikeRolls() {
        func distanceAfterStopping(_ machine: RogueEchoMachine) -> Double {
            var game = trip(on: machine, from: 13)
            for _ in 0..<(30 * 15) { game.advance(1.0 / 30, input: GameInput(watts: 130, strokeRate: strokeRate(machine))) }
            let from = game.distance, speed = game.speed
            for _ in 0..<(30 * 6) { game.advance(1.0 / 30, input: GameInput(watts: 0)) }
            return (game.distance - from) / speed
        }
        XCTAssertGreaterThan(distanceAfterStopping(.ski), distanceAfterStopping(.bike) * 1.5)
        XCTAssertGreaterThan(distanceAfterStopping(.rower), distanceAfterStopping(.bike))
    }

    func testRowerAndSkisSurgeWithEachPullAndTheBikeDoesNot() {
        for machine in RogueEchoMachine.allCases {
            var game = trip(on: machine, from: 13), steps: [Double] = []
            for _ in 0..<(60 * 20) { game.advance(1.0 / 60, input: GameInput(watts: 130, strokeRate: strokeRate(machine))) }
            for _ in 0..<(60 * 3) {
                let from = game.distance
                game.advance(1.0 / 60, input: GameInput(watts: 130, strokeRate: strokeRate(machine)))
                steps.append(game.distance - from)
            }
            let spread = (steps.max() ?? 0) / (steps.min() ?? 1)
            if machine == .bike { XCTAssertLessThan(spread, 1.05) } else { XCTAssertGreaterThan(spread, 1.2, "\(machine)") }
        }
    }

    func testACurrentSlowsTheBoatAndASlopeSlowsTheBike() {
        for machine in RogueEchoMachine.allCases {
            let feel = ExpeditionFeel(machine)
            for grade in [-0.05, 0, 0.05, 0.12] {
                XCTAssertEqual(feel.speed(effort: feel.effort(grade: grade), grade: grade), feel.cruise, accuracy: 0.01)
            }
            XCTAssertLessThan(feel.speed(effort: 1, grade: 0.08), feel.speed(effort: 1, grade: 0))
            XCTAssertGreaterThan(feel.speed(effort: 0.3, grade: 0.12), 0.2, "nobody gets stuck")
            XCTAssertGreaterThan(feel.speed(effort: 0, grade: -0.05), 1, "a descent carries you")
            XCTAssertEqual(feel.speed(effort: 0, grade: 0.05), 0, "and nobody slides back")
        }
    }

    // MARK: Signal

    func testNoSignalADroppedConnectionAndStoppingMidwayAreSafe() {
        for machine in RogueEchoMachine.allCases {
            // Never a reading.
            var silent = trip(on: machine), filter = PowerFilter()
            for _ in 0..<(30 * 60) {
                filter.step(1.0 / 30, latest: nil, age: .infinity)
                silent.advance(1.0 / 30, input: GameInput(watts: filter.watts))
            }
            XCTAssertEqual(silent.distance, 0)
            XCTAssertFalse(silent.isOver)
            XCTAssertNil(silent.result)

            // Readings stop halfway, then come back.
            filter = PowerFilter()
            var game = trip(on: machine)
            for _ in 0..<(30 * 40) {
                filter.step(1.0 / 30, latest: 160, age: 0.5)
                game.advance(1.0 / 30, input: GameInput(watts: filter.watts, strokeRate: strokeRate(machine)))
            }
            let before = game.distance
            for tick in 0..<(30 * 40) {
                filter.step(1.0 / 30, latest: 160, age: 0.5 + Double(tick) / 30)
                game.advance(1.0 / 30, input: GameInput(watts: filter.watts))
            }
            XCTAssertEqual(filter.watts, 0)
            XCTAssertGreaterThanOrEqual(game.distance, before)
            XCTAssertTrue(game.targetWatts.isFinite)

            // Stopping now keeps no stars and opens nothing.
            var book = GameBook()
            XCTAssertNil(game.result)
            XCTAssertEqual(game.stars, [])
            XCTAssertFalse(book.record(game, at: Date(timeIntervalSince1970: 0)))
            XCTAssertEqual(book.openLevel(on: .easy), 1)

            let finished = play(game) { $0.targetWatts }.game
            XCTAssertNotNil(finished.result)
        }
    }

    func testBadReadingsDoNotBreakTheGame() {
        for machine in RogueEchoMachine.allCases {
            var game = trip(on: machine, from: 4)
            for (index, watts) in [0, -50, 2_000, 0, 150, 5_000].enumerated() {
                for _ in 0..<120 { game.advance(1.0 / 60, input: GameInput(watts: Double(watts), strokeRate: index % 2 == 0 ? 0 : 300)) }
                XCTAssertTrue(game.distance.isFinite && game.distance >= 0)
                XCTAssertTrue(game.speed >= 0 && game.speed < 60)
            }
        }
    }

    // MARK: Progress

    func testFinishingOpensTheNextLevelWhateverItsMachine() throws {
        var book = GameBook()
        XCTAssertEqual(book.openLevel(on: .easy), 1)
        let date = Date(timeIntervalSince1970: 0)
        let first = play(trip(1)) { _ in 90 }.game
        XCTAssertTrue(book.record(first, at: date))
        XCTAssertEqual(book.openLevel(on: .easy), 2)
        XCTAssertEqual(book.stars(on: .easy), 1)

        // A stronger trip keeps its average, and stars add up.
        let better = play(trip(1)) { $0.targetWatts }.game
        XCTAssertTrue(book.record(better, at: date))
        XCTAssertFalse(book.record(first, at: date), "an easier trip isn't a best")
        XCTAssertEqual(book.record(level: 1, on: .easy)?.bestWatts, better.result)
        XCTAssertEqual(book.stars(on: .easy), 3)
        XCTAssertEqual(book.best(for: better.configuration), better.result)

        XCTAssertTrue(book.record(play(trip(2)) { $0.targetWatts }.game, at: date))
        XCTAssertEqual(book.openLevel(on: .easy), 3)
        // Skipping ahead opens nothing.
        _ = book.record(play(trip(9)) { $0.targetWatts }.game, at: date)
        XCTAssertEqual(book.openLevel(on: .easy), 3)
        for level in 3...36 { _ = book.record(play(trip(level)) { _ in 300 }.game, at: date) }
        XCTAssertEqual(book.openLevel(on: .easy), 36)
        XCTAssertEqual(try JSONDecoder().decode(GameBook.self, from: JSONEncoder().encode(book)), book)
    }

    /// The file an earlier version wrote still opens, with its results, and has room for the expedition.
    func testGameBookFromBeforeTheExpeditionStillLoads() throws {
        let old = """
        {"bests":{"slalom.5":820,"hillClimb.3":201},"steadyWatts":{"rower":140},"minutes":10,
         "courses":[{"configuration":{"kind":"hillClimb","minutes":3,"steadyWatts":150,"seed":7},"bestSeconds":201,"date":0,
                     "ghost":{"distances":[0,2,5]}}]}
        """
        var book = try JSONDecoder().decode(GameBook.self, from: Data(old.utf8))
        XCTAssertEqual(book.best(for: GameConfiguration(kind: .slalom, minutes: 5, steadyWatts: 100, seed: 1)), 820)
        XCTAssertEqual(book.courses.first?.bestSeconds, 201)
        XCTAssertEqual(book.courses.first?.configuration.machine, .bike)
        XCTAssertEqual(book.steadyWatts(for: .rower), 140)
        XCTAssertEqual(book.minutes, 10)
        XCTAssertEqual(book.openLevel(on: .easy), 1)
        XCTAssertTrue(book.record(play(trip(1)) { $0.targetWatts }.game, at: Date(timeIntervalSince1970: 0)))
        XCTAssertEqual(book.openLevel(on: .easy), 2)
        XCTAssertEqual(book.courses.count, 1)
    }

    /// The file from before there were difficulties: its levels are easy ones, and nothing is lost.
    func testProgressFromBeforeDifficultiesIsKeptOnEasy() throws {
        let old = """
        {"bests":{},"courses":[],"steadyWatts":{"bike":180},"minutes":5,
         "trips":{"1":{"bestWatts":171,"stars":[0,2]},"2":{"bestWatts":122,"stars":[0]}}}
        """
        var book = try JSONDecoder().decode(GameBook.self, from: Data(old.utf8))
        XCTAssertEqual(book.difficulty, .easy)
        XCTAssertEqual(book.record(level: 1, on: .easy), ExpeditionRecord(bestWatts: 171, stars: [.finish, .power]))
        XCTAssertEqual(book.stars(on: .easy), 3)
        XCTAssertEqual(book.openLevel(on: .easy), 3)

        // Another difficulty starts at level 1, with nothing finished.
        book.difficulty = .hard
        for difficulty in ExpeditionDifficulty.allCases where difficulty != .easy {
            XCTAssertEqual(book.openLevel(on: difficulty), 1)
            XCTAssertEqual(book.stars(on: difficulty), 0)
            XCTAssertNil(book.record(level: 1, on: difficulty))
            XCTAssertFalse(book.isOpen(level: 2, on: difficulty))
        }
        let copy = try JSONDecoder().decode(GameBook.self, from: JSONEncoder().encode(book))
        XCTAssertEqual(copy, book)
        XCTAssertEqual(copy.difficulty, .hard)
    }

    /// Finishing level 1 on Easy doesn't finish it on Medium.
    func testEachDifficultyHasItsOwnProgress() throws {
        var book = GameBook()
        let date = Date(timeIntervalSince1970: 0)
        func finish(_ level: Int, on difficulty: ExpeditionDifficulty) -> Bool { book.record(play(trip(level, on: difficulty)) { _ in 100 }.game, at: date) }
        XCTAssertTrue(finish(1, on: .easy))
        XCTAssertTrue(finish(2, on: .easy))
        XCTAssertEqual(ExpeditionDifficulty.allCases.map { book.openLevel(on: $0) }, [3, 1, 1, 1])
        XCTAssertTrue(finish(1, on: .medium), "the first trip is a best, whatever Easy says")
        XCTAssertEqual(ExpeditionDifficulty.allCases.map { book.openLevel(on: $0) }, [3, 2, 1, 1])
        XCTAssertEqual(ExpeditionDifficulty.allCases.map { book.stars(on: $0) }, [2, 1, 0, 0])
        XCTAssertNil(book.record(level: 2, on: .medium))
        XCTAssertNil(book.best(for: trip(2, on: .medium).configuration))

        // A level finished while every difficulty shared its open levels can still be played, and opens nothing on its own.
        XCTAssertTrue(finish(4, on: .hard))
        XCTAssertEqual(book.openLevel(on: .hard), 1)
        XCTAssertEqual((1...5).map { book.isOpen(level: $0, on: .hard) }, [true, false, false, true, false])
        XCTAssertEqual(try JSONDecoder().decode(GameBook.self, from: JSONEncoder().encode(book)), book)
    }

    func testEveryGameKnowsItsMachine() {
        for kind in GameKind.allCases {
            let configuration = GameConfiguration(kind: kind, steadyWatts: 150, seed: 1, level: 3)
            XCTAssertEqual(configuration.machine, kind == .expedition ? ExpeditionLevel.level(3).machine : kind.machine)
        }
        XCTAssertEqual(GameKind.allCases.filter { $0.machine == nil }, [.expedition])
    }

    func testAnUnknownLevelFallsBackToTheMap() {
        XCTAssertEqual(ExpeditionLevel.level(nil).number, 1)
        XCTAssertEqual(ExpeditionLevel.level(-4).number, 1)
        XCTAssertEqual(ExpeditionLevel.level(99).number, 36)
    }
}
