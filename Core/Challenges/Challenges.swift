import Foundation

/// One day of a challenge: `sets` sets of `target`, or a rest day.
struct ChallengeDay: Hashable, Sendable {
    var number: Int
    var target: SetTarget
    var sets: Int
    var isRest: Bool
}

struct Challenge: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let summary: String
    let symbol: String
    let exerciseID: String
    let days: [ChallengeDay]

    var trainingDays: [ChallengeDay] { days.filter { !$0.isRest } }

    func day(_ number: Int) -> ChallengeDay? { days.first { $0.number == number } }

    func plan(for day: ChallengeDay) -> WorkoutPlan {
        WorkoutPlan(title: "\(title) · Day \(day.number)", blocks: [
            .straightSets(exerciseID, count: day.sets, target: day.target, recovery: .rest(60)),
        ])
    }
}

/// Points a completed workout at the challenge day it finished.
struct ChallengeDayRef: Codable, Hashable, Sendable {
    var challengeID: String
    var day: Int
}

/// A challenge the person started. Progress comes from workouts tagged with `ChallengeDayRef`.
struct ChallengeEnrollment: Codable, Hashable, Identifiable, Sendable {
    var challengeID: String
    var startedAt: Date
    var id: String { challengeID }
}

enum ChallengeCatalog {
    static let length = 30

    static let all: [Challenge] = [plankLadder, pushUps100, squats200]

    static func challenge(id: String) -> Challenge? { all.first { $0.id == id } }

    /// Every 7th day is a rest day.
    private static func days(_ make: (Int) -> (SetTarget, Int)) -> [ChallengeDay] {
        (1...length).map { number in
            if number % 7 == 0 { return ChallengeDay(number: number, target: .reps(0), sets: 0, isRest: true) }
            let (target, sets) = make(number)
            return ChallengeDay(number: number, target: target, sets: sets, isRest: false)
        }
    }

    /// 20 s on day 1, +4 s a day → 2:16 on day 30.
    static let plankLadder = Challenge(
        id: "plank-ladder", title: "Plank ladder", summary: "Build to a 2-minute plank in 30 days.",
        symbol: "figure.core.training", exerciseID: ExerciseLibrary.ID.plank,
        days: days { (.duration(seconds: 20 + 4 * ($0 - 1)), 1) })

    /// 20 total push-ups on day 1 (+3 a day) in 5 sets → 107 on day 30.
    static let pushUps100 = Challenge(
        id: "push-ups-100", title: "100 push-ups", summary: "Work up to 100+ push-ups in a day, in five sets.",
        symbol: "figure.strengthtraining.functional", exerciseID: ExerciseLibrary.ID.pushUp,
        days: days { (.reps(Int((Double(20 + 3 * ($0 - 1)) / 5).rounded(.up))), 5) })

    /// 50 squats on day 1 (+5 a day) in 5 sets → 195 on day 30.
    static let squats200 = Challenge(
        id: "squats-200", title: "Squat 200", summary: "Get close to 200 squats a day in 30 days.",
        symbol: "figure.cross.training", exerciseID: ExerciseLibrary.ID.airSquat,
        days: days { (.reps(Int((Double(50 + 5 * ($0 - 1)) / 5).rounded(.up))), 5) })
}

/// Where someone is in a challenge.
struct ChallengeProgress: Hashable, Sendable {
    let challenge: Challenge
    let enrollment: ChallengeEnrollment
    let completedDays: Set<Int>
    /// Calendar day of the challenge today (1-based), capped at the length.
    let calendarDay: Int

    init(challenge: Challenge, enrollment: ChallengeEnrollment, workouts: [CompletedWorkout],
         now: Date, calendar: Calendar = .current) {
        self.challenge = challenge
        self.enrollment = enrollment
        self.completedDays = Set(workouts.compactMap { workout in
            workout.challengeDay.flatMap { $0.challengeID == challenge.id ? $0.day : nil }
        })
        let elapsed = calendar.dateComponents([.day], from: calendar.startOfDay(for: enrollment.startedAt),
                                              to: calendar.startOfDay(for: now)).day ?? 0
        self.calendarDay = min(max(elapsed + 1, 1), challenge.days.count)
    }

    /// First training day not done yet (catch-up allowed). Nil when finished.
    var nextDay: ChallengeDay? {
        challenge.trainingDays.first { !completedDays.contains($0.number) }
    }

    var isRestDayToday: Bool { challenge.day(calendarDay)?.isRest == true }

    var fractionComplete: Double {
        let total = challenge.trainingDays.count
        return total == 0 ? 0 : Double(completedDays.count) / Double(total)
    }

    var isComplete: Bool { nextDay == nil }

    /// Training days behind schedule.
    var daysBehind: Int {
        let scheduled = challenge.trainingDays.filter { $0.number <= calendarDay }.count
        return max(scheduled - completedDays.count, 0)
    }
}
