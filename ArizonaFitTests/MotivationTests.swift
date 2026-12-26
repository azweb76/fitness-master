import XCTest
@testable import ArizonaFit

final class MotivationTests: XCTestCase {
    var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Phoenix")!
        calendar.firstWeekday = 1
        return calendar
    }()

    /// December 2026: the 1st is a Tuesday; weeks start on Sundays (6th, 13th, 20th, 27th).
    func day(_ day: Int, month: Int = 12, hour: Int = 9) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    func workout(on date: Date, minutes: Int, title: String = "W", log: [LoggedSet] = [],
                 challenge: ChallengeDayRef? = nil) -> CompletedWorkout {
        CompletedWorkout(programSessionID: nil, kind: nil, title: title,
                         summary: WorkoutSummary(startedAt: date, endedAt: date.addingTimeInterval(TimeInterval(minutes * 60)),
                                                 activeSeconds: minutes * 60, completedSets: 1, skippedSets: 0, volume: 0,
                                                 endedEarly: false),
                         log: log, challengeDay: challenge)
    }

    func set(_ id: String, reps: Int? = nil, weight: Double? = nil, on date: Date) -> LoggedSet {
        LoggedSet(position: WorkoutPosition(block: 0, set: 0), exerciseID: id, target: .reps(10),
                  result: SetResult(reps: reps, durationSeconds: nil, weight: weight), skipped: false,
                  startedAt: date, endedAt: date)
    }

    func log(_ days: [Int], minutes: Int = 30) -> TrainingLog {
        TrainingLog(workouts: days.map { workout(on: day($0), minutes: minutes) }, calendar: calendar)
    }

    // MARK: Streak shields

    func testThreeDayWeekEarnsAShield() {
        // Week of Dec 6: 7, 9, 11 → a shield once the week ends (Sunday the 13th).
        XCTAssertEqual(log([7, 9, 11]).streakStatus(now: day(12)).shields, 0)
        XCTAssertEqual(log([7, 9, 11]).streakStatus(now: day(13)).shields, 1)
        XCTAssertEqual(log([7, 9]).streakStatus(now: day(13)).shields, 0)
    }

    func testShieldCoversOneMissedDayEach() {
        // Shield earned for the week of the 6th. Then 13 is a free rest day, 14 uses the shield, 15 breaks it.
        let training = log([7, 9, 11, 12])
        let saved = training.streakStatus(now: day(15))
        XCTAssertEqual(saved.days, 4)
        XCTAssertEqual(saved.shields, 0)
        XCTAssertEqual(saved.shieldDays, [calendar.startOfDay(for: day(14))])
        XCTAssertEqual(training.streakStatus(now: day(16)).days, 0)
    }

    func testShieldsCapAtTwo() {
        // Three full weeks of 3+ days, no gaps past a rest day.
        let days = [6, 8, 10, 12, 13, 15, 17, 19, 20, 22, 24, 26]
        let status = log(days).streakStatus(now: day(27))
        XCTAssertEqual(status.shields, 2)
        XCTAssertEqual(status.days, days.count)
        XCTAssertEqual(status.best, days.count)
    }

    func testWorkoutResetsShieldCoverage() {
        // Two shields banked by the 20th. Miss 21–23 (22, 23 use shields), work out 24, then miss 25–27: 26 breaks.
        let training = log([6, 8, 10, 12, 13, 15, 17, 19, 20, 24])
        XCTAssertEqual(training.streakStatus(now: day(25)).days, 10)
        XCTAssertEqual(training.streakStatus(now: day(25)).shields, 0)
        XCTAssertEqual(training.streakStatus(now: day(27)).days, 0)
    }

    // MARK: XP and levels

    func testLevels() {
        XCTAssertEqual(XPRules.xpToReach(level: 1), 0)
        XCTAssertEqual(XPRules.xpToReach(level: 2), 250)
        XCTAssertEqual(XPRules.xpToReach(level: 3), 750)
        let level = XPRules.level(forXP: 1000)
        XCTAssertEqual(level.number, 3)
        XCTAssertEqual(level.title, "Desert Walker")
        XCTAssertEqual(level.xpIntoLevel, 250)
        XCTAssertEqual(level.xpForLevel, 750)
        XCTAssertEqual(XPRules.level(forXP: 0).title, "Rookie")
        XCTAssertEqual(XPRules.level(forXP: 1_000_000).title, "Grand Canyon Legend")
    }

    func testXPForAWorkout() {
        XCTAssertEqual(XPRules.xp(forMinutes: 30), 70)
        XCTAssertEqual(XPRules.xp(forMinutes: 200), 190)   // capped at 90 minutes
        // One 30-minute workout that meets a 30-minute goal and earns "First step".
        let status = MotivationStatus.compute(log: log([7]), goalMinutes: 30, now: day(7, hour: 20))
        XCTAssertEqual(status.xp, 70 + 25 + 100)
        XCTAssertEqual(Set(status.badges.keys), [.firstWorkout])
    }

    func testInactivityWarnsBeforeIncreasingDailyLosses() throws {
        let started = day(7)
        let training = log([7])
        func status(at now: Date) -> MotivationStatus {
            MotivationStatus.compute(log: training, goalMinutes: 30, now: now, xpDecayStartedAt: started)
        }

        let beforeLoss = status(at: day(10).addingTimeInterval(-1))
        XCTAssertEqual(beforeLoss.xp, 195)
        XCTAssertEqual(try XCTUnwrap(beforeLoss.nextXPLoss), .init(date: day(10), points: 10))
        XCTAssertEqual(status(at: day(10)).xp, 185)
        XCTAssertEqual(status(at: day(11)).xp, 170)
        let fifthDay = status(at: day(12))
        XCTAssertEqual(fifthDay.xp, 150)
        XCTAssertEqual(fifthDay.nextXPLoss, .init(date: day(13), points: 25))
    }

    func testHealthWorkoutResetsInactivityWithoutRestoringLostXP() {
        let imported = ExternalWorkout(id: UUID(), activityName: "Walk", symbol: "figure.walk",
                                       sourceName: "Workout", startDate: day(11, hour: 10),
                                       endDate: day(11, hour: 11), durationSeconds: 1800,
                                       distanceMeters: nil, activeCalories: nil)
        let training = TrainingLog(workouts: log([7]).workouts, external: [imported], calendar: calendar)
        let status = MotivationStatus.compute(log: training, goalMinutes: 30, now: day(12),
                                              xpDecayStartedAt: day(7))
        XCTAssertEqual(status.xp, 170 + 70 + 25)
        XCTAssertEqual(status.nextXPLoss, .init(date: day(14, hour: 10), points: 10))
    }

    func testInactivityStartsProspectivelyAndLossStopsAtZero() {
        let started = day(15)
        let training = log([7])
        let activated = MotivationStatus.compute(log: training, goalMinutes: 30, now: started,
                                                 xpDecayStartedAt: started)
        XCTAssertEqual(activated.xp, 195)
        XCTAssertEqual(activated.nextXPLoss, .init(date: day(18), points: 10))

        let empty = MotivationStatus.compute(log: training, goalMinutes: 30, now: day(30),
                                             xpDecayStartedAt: started)
        XCTAssertEqual(empty.xp, 0)
        XCTAssertNil(empty.nextXPLoss)

        let returned = MotivationStatus.compute(log: log([7, 30]), goalMinutes: 30, now: day(30),
                                                xpDecayStartedAt: started)
        XCTAssertEqual(returned.xp, 95)
        XCTAssertEqual(returned.nextXPLoss, .init(date: day(30).addingTimeInterval(3 * XPRules.inactivityDay), points: 10))
    }

    // MARK: Badges

    func testTimeOfDayAndWeekendBadges() {
        let training = TrainingLog(workouts: [
            workout(on: day(5, hour: 5), minutes: 10),          // Saturday, before 6
            workout(on: day(6, hour: 21), minutes: 10),         // Sunday night
            workout(on: day(15, month: 7, hour: 6), minutes: 10),
        ], calendar: calendar)
        let badges = MotivationStatus.compute(log: training, goalMinutes: 30, now: day(31)).badges
        XCTAssertNotNil(badges[.earlyBird])
        XCTAssertNotNil(badges[.nightOwl])
        XCTAssertNotNil(badges[.weekendWarrior])
        XCTAssertEqual(badges[.beatTheHeat], day(15, month: 7, hour: 6))
    }

    func testJustFiveAndPushUpBadges() {
        let date = day(10)
        let training = TrainingLog(workouts: [
            workout(on: date, minutes: 5, title: QuickWorkouts.justFiveTitle,
                    log: [set("push-up", reps: 60, on: date)]),
            workout(on: day(10, hour: 18), minutes: 5, log: [set("incline-push-up", reps: 40, on: date)]),
        ], calendar: calendar)
        let badges = MotivationStatus.compute(log: training, goalMinutes: 30, now: day(11)).badges
        XCTAssertNotNil(badges[.justFive])
        XCTAssertEqual(badges[.hundredPushUps], day(10, hour: 18))
    }

    func testRecordEventsSkipFirstLog() {
        let training = TrainingLog(workouts: [
            workout(on: day(1), minutes: 30, log: [set("goblet-squat", reps: 10, weight: 25, on: day(1))]),
            workout(on: day(3), minutes: 30, log: [set("goblet-squat", reps: 8, weight: 30, on: day(3)),
                                                   set("goblet-squat", reps: 9, weight: 30, on: day(3))]),
            workout(on: day(5), minutes: 30, log: [set("goblet-squat", reps: 8, weight: 30, on: day(5))]),
        ], calendar: calendar)
        let events = training.recordEvents()
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.date, day(3))
        XCTAssertNotNil(MotivationStatus.compute(log: training, goalMinutes: 30, now: day(6)).badges[.firstRecord])
    }

    func testChallengeChampion() {
        let challenge = ChallengeCatalog.all[0]
        var workouts = challenge.trainingDays.dropLast().map {
            workout(on: day(1), minutes: 5, challenge: ChallengeDayRef(challengeID: challenge.id, day: $0.number))
        }
        XCTAssertNil(MotivationStatus.compute(log: TrainingLog(workouts: workouts, calendar: calendar),
                                              goalMinutes: 30, now: day(2)).badges[.challengeChampion])
        workouts.append(workout(on: day(1, hour: 12), minutes: 5,
                                challenge: ChallengeDayRef(challengeID: challenge.id, day: challenge.trainingDays.last!.number)))
        XCTAssertNotNil(MotivationStatus.compute(log: TrainingLog(workouts: workouts, calendar: calendar),
                                                 goalMinutes: 30, now: day(2)).badges[.challengeChampion])
    }

    // MARK: Celebration

    func testCelebrationDiff() {
        let earlier = (1...38).map { workout(on: day($0 % 28 + 1, month: 11), minutes: 30) }   // 1,140 minutes
        let new = workout(on: day(10), minutes: 30, log: [set("plank", reps: nil, on: day(10))])
        let before = MotivationStatus.compute(log: TrainingLog(workouts: earlier, calendar: calendar), goalMinutes: 30, now: day(10, hour: 12))
        let after = MotivationStatus.compute(log: TrainingLog(workouts: earlier + [new], calendar: calendar),
                                             goalMinutes: 30, now: day(10, hour: 12))
        let celebration = Celebration(before: before, after: after, workoutID: new.id)
        XCTAssertEqual(celebration.xpGained, 70 + 25 + 100 * celebration.newBadges.count)
    }

    func testJustFivePlanIsAboutFiveMinutes() {
        let seconds = WorkoutEstimate.seconds(for: QuickWorkouts.justFive)
        XCTAssertGreaterThan(seconds, 4 * 60)
        XCTAssertLessThan(seconds, 7 * 60)
        for block in QuickWorkouts.justFive.blocks {
            XCTAssertNotNil(ExerciseLibrary.bundled.exercise(id: block.exerciseID), block.exerciseID)
        }
    }
}
