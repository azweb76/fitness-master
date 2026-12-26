import Foundation

// MARK: - XP and levels

/// Where you are on the level ladder.
struct XPLevel: Hashable, Sendable {
    var number: Int
    var title: String
    /// XP earned since reaching this level.
    var xpIntoLevel: Int
    /// XP this level takes, start to finish.
    var xpForLevel: Int
    var xpToNext: Int { max(xpForLevel - xpIntoLevel, 0) }
    var progress: Double { xpForLevel > 0 ? min(Double(xpIntoLevel) / Double(xpForLevel), 1) : 0 }
}

/// How workouts turn into XP, and XP into levels.
enum XPRules {
    static let perWorkout = 10
    static let perMinute = 2
    /// Minutes past this in one workout earn no more XP.
    static let minuteCap = 90
    static let goalDay = 25
    static let personalRecord = 30
    static let challengeDay = 20
    static let badge = 100

    static let inactivityDay: TimeInterval = 24 * 60 * 60
    private static let daysBeforeFirstLoss = 3
    private static let firstDailyLoss = 10
    private static let dailyLossIncrease = 5

    struct InactivityLoss: Hashable, Sendable {
        var date: Date
        var points: Int
    }

    static func balance(awards: [Date: Int], workouts: Set<Date>, decayStartedAt: Date?,
                        now: Date) -> (xp: Int, nextLoss: InactivityLoss?) {
        guard let decayStartedAt, decayStartedAt <= now else {
            return (awards.values.reduce(0, +), nil)
        }
        var xp = 0
        var inactivityStart = decayStartedAt
        var chargedDays = 0

        func chargeLoss(through date: Date) {
            let elapsedDays = Int(max(date.timeIntervalSince(inactivityStart), 0) / inactivityDay)
            let lossDays = max(elapsedDays - daysBeforeFirstLoss + 1, 0)
            // Sum the daily losses in this interval using the first and last day's amounts.
            let newDays = lossDays - chargedDays
            let loss = newDays * firstDailyLoss + dailyLossIncrease * newDays * (chargedDays + lossDays - 1) / 2
            xp -= min(xp, loss)
            chargedDays = lossDays
        }

        for date in awards.keys.sorted() {
            if date >= decayStartedAt {
                chargeLoss(through: date)
                if workouts.contains(date) {
                    inactivityStart = date
                    chargedDays = 0
                }
            }
            xp += awards[date, default: 0]
        }
        chargeLoss(through: now)
        let nextLoss = xp > 0 ? InactivityLoss(
            date: inactivityStart.addingTimeInterval(Double(chargedDays + daysBeforeFirstLoss) * inactivityDay),
            points: min(xp, firstDailyLoss + chargedDays * dailyLossIncrease)
        ) : nil
        return (xp, nextLoss)
    }

    static let titles = [
        "Rookie", "Trail Starter", "Desert Walker", "Canyon Climber", "Mesa Mover",
        "Saguaro Strong", "Monsoon Chaser", "Red Rock Ranger", "Sky Island Summiter", "Grand Canyon Legend",
    ]

    static func xp(forMinutes minutes: Double) -> Int {
        perWorkout + perMinute * Int(min(max(minutes, 0), Double(minuteCap)).rounded())
    }

    /// Total XP needed to reach a level: 250, 750, 1,500, 2,500, … (each level takes 250 more than the last).
    static func xpToReach(level: Int) -> Int {
        let n = max(level, 1)
        return 250 * (n - 1) * n / 2
    }

    static func level(forXP xp: Int) -> XPLevel {
        var number = 1
        while xpToReach(level: number + 1) <= xp { number += 1 }
        let start = xpToReach(level: number)
        return XPLevel(number: number, title: titles[min(number, titles.count) - 1],
                       xpIntoLevel: xp - start, xpForLevel: xpToReach(level: number + 1) - start)
    }
}

// MARK: - Badges

enum Badge: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case firstWorkout, justFive, earlyBird, beatTheHeat, nightOwl, weekendWarrior
    case tenWorkouts, fiftyWorkouts, hundredWorkouts, tenInAMonth
    case streak7, streak20, streak50, shieldSaved
    case firstRecord, tenRecords, hundredPushUps
    case thousandMinutes, challengeChampion

    var id: String { rawValue }

    var title: String {
        switch self {
        case .firstWorkout: return "First step"
        case .justFive: return "Showed up"
        case .earlyBird: return "Early bird"
        case .beatTheHeat: return "Beat the heat"
        case .nightOwl: return "Night owl"
        case .weekendWarrior: return "Weekend warrior"
        case .tenWorkouts: return "Ten down"
        case .fiftyWorkouts: return "Fifty strong"
        case .hundredWorkouts: return "Century club"
        case .tenInAMonth: return "Ten in a month"
        case .streak7: return "One week strong"
        case .streak20: return "On fire"
        case .streak50: return "Unstoppable"
        case .shieldSaved: return "Saved by the shield"
        case .firstRecord: return "New best"
        case .tenRecords: return "Record breaker"
        case .hundredPushUps: return "100 push-ups"
        case .thousandMinutes: return "1,000 minutes"
        case .challengeChampion: return "Challenge champion"
        }
    }

    var detail: String {
        switch self {
        case .firstWorkout: return "Finish your first workout."
        case .justFive: return "Finish a Just 5 minutes workout."
        case .earlyBird: return "Start a workout before 6 am."
        case .beatTheHeat: return "Work out before 7 am in the summer (June to September)."
        case .nightOwl: return "Start a workout at 8 pm or later."
        case .weekendWarrior: return "Work out on both Saturday and Sunday of one weekend."
        case .tenWorkouts: return "Finish 10 workouts."
        case .fiftyWorkouts: return "Finish 50 workouts."
        case .hundredWorkouts: return "Finish 100 workouts."
        case .tenInAMonth: return "Work out on 10 days in one month."
        case .streak7: return "Reach a 7-day streak."
        case .streak20: return "Reach a 20-day streak."
        case .streak50: return "Reach a 50-day streak."
        case .shieldSaved: return "Have a streak shield save your streak."
        case .firstRecord: return "Beat one of your personal records."
        case .tenRecords: return "Beat your personal records 10 times."
        case .hundredPushUps: return "Do 100 push-ups in one day."
        case .thousandMinutes: return "Work out for 1,000 minutes in all."
        case .challengeChampion: return "Finish every day of a 30-day challenge."
        }
    }

    var symbol: String {
        switch self {
        case .firstWorkout: return "figure.walk"
        case .justFive: return "timer"
        case .earlyBird: return "sunrise.fill"
        case .beatTheHeat: return "thermometer.sun.fill"
        case .nightOwl: return "moon.stars.fill"
        case .weekendWarrior: return "calendar"
        case .tenWorkouts: return "10.circle.fill"
        case .fiftyWorkouts: return "50.circle.fill"
        case .hundredWorkouts: return "100.circle"
        case .tenInAMonth: return "calendar.badge.checkmark"
        case .streak7: return "flame"
        case .streak20: return "flame.fill"
        case .streak50: return "bolt.fill"
        case .shieldSaved: return "shield.fill"
        case .firstRecord: return "trophy"
        case .tenRecords: return "trophy.fill"
        case .hundredPushUps: return "figure.strengthtraining.functional"
        case .thousandMinutes: return "clock.fill"
        case .challengeChampion: return "medal.fill"
        }
    }
}

// MARK: - Personal record events

/// One time a set beat the best before it (the first time you log an exercise isn't a record).
struct RecordEvent: Hashable, Sendable {
    var exerciseID: String
    var workoutID: UUID
    var date: Date
}

extension TrainingLog {
    /// Every set that beat an earlier best, oldest first. At most one event per exercise per workout.
    func recordEvents() -> [RecordEvent] {
        var best: [String: (reps: Int, weight: Double, seconds: Int)] = [:]
        var events: [RecordEvent] = []
        for workout in workouts {
            var improvedHere: Set<String> = []
            for set in workout.log where !set.skipped {
                guard let result = set.result else { continue }
                let reps = result.reps ?? 0, weight = result.weight ?? 0, seconds = result.durationSeconds ?? 0
                guard let previous = best[set.exerciseID] else {
                    best[set.exerciseID] = (reps, weight, seconds)
                    continue
                }
                let improved = reps > previous.reps || weight > previous.weight || seconds > previous.seconds
                best[set.exerciseID] = (max(reps, previous.reps), max(weight, previous.weight), max(seconds, previous.seconds))
                if improved, !improvedHere.contains(set.exerciseID) {
                    improvedHere.insert(set.exerciseID)
                    events.append(RecordEvent(exerciseID: set.exerciseID, workoutID: workout.id, date: workout.date))
                }
            }
        }
        return events
    }
}

// MARK: - Everything together

/// XP, level, badges and the streak, all worked out from history.
struct MotivationStatus: Hashable, Sendable {
    var xp: Int
    var level: XPLevel
    var nextXPLoss: XPRules.InactivityLoss?
    /// Earned badges and the day each was earned.
    var badges: [Badge: Date]
    var streak: StreakStatus
    var records: [RecordEvent]

    var earnedBadges: [(badge: Badge, date: Date)] {
        badges.map { ($0.key, $0.value) }.sorted { $0.date == $1.date ? $0.badge.rawValue < $1.badge.rawValue : $0.date > $1.date }
    }

    static let justFiveTitle = "Just 5 minutes"

    static func compute(log: TrainingLog, goalMinutes: Int, now: Date,
                        xpDecayStartedAt: Date? = nil) -> MotivationStatus {
        let calendar = log.calendar
        struct Entry { var date: Date; var minutes: Double; var app: CompletedWorkout? }
        let entries = (log.workouts.map { Entry(date: $0.date, minutes: $0.minutes, app: $0) }
            + log.external.map { Entry(date: $0.startDate, minutes: $0.minutes, app: nil) })
            .filter { $0.date <= now }
            .sorted { $0.date < $1.date }
        let streak = log.streakStatus(now: now)
        let records = log.recordEvents().filter { $0.date <= now }
        var badges: [Badge: Date] = [:]
        func earn(_ badge: Badge, _ date: Date?) {
            guard let date else { return }
            if let existing = badges[badge], existing <= date { return }
            badges[badge] = date
        }

        // Counts and times of day.
        var minutesSoFar = 0.0
        var daysPerMonth: [DateComponents: Set<Date>] = [:]
        var pushUpsPerDay: [Date: Int] = [:]
        var weekendDays: [Date: Set<Int>] = [:]
        for (index, entry) in entries.enumerated() {
            let count = index + 1
            if count == 1 { earn(.firstWorkout, entry.date) }
            if count == 10 { earn(.tenWorkouts, entry.date) }
            if count == 50 { earn(.fiftyWorkouts, entry.date) }
            if count == 100 { earn(.hundredWorkouts, entry.date) }
            let hour = calendar.component(.hour, from: entry.date)
            let month = calendar.component(.month, from: entry.date)
            if hour < 6 { earn(.earlyBird, entry.date) }
            if hour < 7, (6...9).contains(month) { earn(.beatTheHeat, entry.date) }
            if hour >= 20 { earn(.nightOwl, entry.date) }
            if entry.app?.title == justFiveTitle { earn(.justFive, entry.date) }

            let beforeMinutes = minutesSoFar
            minutesSoFar += entry.minutes
            if beforeMinutes < 1000, minutesSoFar >= 1000 { earn(.thousandMinutes, entry.date) }

            let day = calendar.startOfDay(for: entry.date)
            let monthKey = calendar.dateComponents([.year, .month], from: entry.date)
            daysPerMonth[monthKey, default: []].insert(day)
            if daysPerMonth[monthKey]?.count == 10 { earn(.tenInAMonth, entry.date) }

            let weekday = calendar.component(.weekday, from: entry.date)   // 1 Sunday … 7 Saturday
            if weekday == 7 || weekday == 1 {
                // Key the weekend by its Saturday.
                let saturday = weekday == 7 ? day : (calendar.date(byAdding: .day, value: -1, to: day) ?? day)
                weekendDays[saturday, default: []].insert(weekday)
                if weekendDays[saturday]?.count == 2 { earn(.weekendWarrior, entry.date) }
            }

            if let workout = entry.app {
                let pushUps = workout.log.filter { !$0.skipped && $0.exerciseID.contains("push-up") }
                    .reduce(0) { $0 + ($1.result?.reps ?? 0) }
                if pushUps > 0 {
                    pushUpsPerDay[day, default: 0] += pushUps
                    if pushUpsPerDay[day, default: 0] >= 100 { earn(.hundredPushUps, entry.date) }
                }
            }
        }

        // Streaks and shields.
        earn(.streak7, streak.reachedOn[7])
        earn(.streak20, streak.reachedOn[20])
        earn(.streak50, streak.reachedOn[50])
        earn(.shieldSaved, streak.shieldDays.first)

        // Records.
        earn(.firstRecord, records.first?.date)
        if records.count >= 10 { earn(.tenRecords, records[9].date) }

        // Challenges: every training day done.
        var challengeDays: [String: Set<Int>] = [:]
        for workout in log.workouts where workout.date <= now {
            guard let ref = workout.challengeDay else { continue }
            challengeDays[ref.challengeID, default: []].insert(ref.day)
            if let challenge = ChallengeCatalog.challenge(id: ref.challengeID),
               Set(challenge.trainingDays.map(\.number)).isSubset(of: challengeDays[ref.challengeID] ?? []) {
                earn(.challengeChampion, workout.date)
            }
        }

        // Date each award so XP earned after an inactive gap can't pay for that gap.
        var awards: [Date: Int] = [:]
        var dailyMinutes: [Date: Double] = [:]
        for entry in entries {
            awards[entry.date, default: 0] += XPRules.xp(forMinutes: entry.minutes)
            let day = calendar.startOfDay(for: entry.date)
            let previous = dailyMinutes[day]
            dailyMinutes[day, default: 0] += entry.minutes
            if (previous.map { $0 < Double(goalMinutes) } ?? true),
               dailyMinutes[day, default: 0] >= Double(goalMinutes) {
                awards[entry.date, default: 0] += XPRules.goalDay
            }
            if entry.app?.challengeDay != nil { awards[entry.date, default: 0] += XPRules.challengeDay }
        }
        for record in records { awards[record.date, default: 0] += XPRules.personalRecord }
        for date in badges.values { awards[date, default: 0] += XPRules.badge }

        let result = XPRules.balance(awards: awards, workouts: Set(entries.map(\.date)),
                                     decayStartedAt: xpDecayStartedAt, now: now)
        return MotivationStatus(xp: result.xp, level: XPRules.level(forXP: result.xp),
                                nextXPLoss: result.nextLoss, badges: badges, streak: streak, records: records)
    }
}

// MARK: - Celebration

/// What one workout earned, for the finish screen.
struct Celebration: Hashable, Sendable {
    var xpGained: Int
    var level: XPLevel
    var leveledUp: Bool
    var newBadges: [Badge]
    /// Exercises that set a new personal record in this workout.
    var newRecords: [String]
    var streakDays: Int
    var shields: Int

    init(before: MotivationStatus, after: MotivationStatus, workoutID: UUID) {
        xpGained = max(after.xp - before.xp, 0)
        level = after.level
        leveledUp = after.level.number > before.level.number
        newBadges = Badge.allCases.filter { after.badges[$0] != nil && before.badges[$0] == nil }
        newRecords = after.records.filter { $0.workoutID == workoutID }.map(\.exerciseID)
        streakDays = after.streak.days
        shields = after.streak.shields
    }
}
