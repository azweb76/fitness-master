import Foundation

/// One day of a challenge: `sets` sets of `target`, or a rest day.
struct ChallengeDay: Hashable, Sendable {
    var number: Int
    var target: SetTarget
    var sets: Int
    var isRest: Bool
    /// A short routine instead of one exercise (posture and sitting challenges).
    var blocks: [PlannedBlock]? = nil
}

struct Challenge: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let summary: String
    let symbol: String
    let exerciseID: String
    let days: [ChallengeDay]
    /// What it improves and why it matters.
    var helps: String = ""

    var trainingDays: [ChallengeDay] { days.filter { !$0.isRest } }

    func day(_ number: Int) -> ChallengeDay? { days.first { $0.number == number } }

    func plan(for day: ChallengeDay) -> WorkoutPlan {
        if let blocks = day.blocks {
            return WorkoutPlan(title: "\(title) · Day \(day.number)", blocks: blocks)
        }
        return WorkoutPlan(title: "\(title) · Day \(day.number)", blocks: [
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

    static let all: [Challenge] = [plankLadder, pushUps100, squats200,
                                   pelvicTiltFix, postureReset, hipMobility, deskBreaks]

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
        days: days { (.duration(seconds: 20 + 4 * ($0 - 1)), 1) },
        helps: "A longer plank means a core that holds your spine steady for longer, protecting your back when you lift, carry and sit.")

    /// 20 total push-ups on day 1 (+3 a day) in 5 sets → 107 on day 30.
    static let pushUps100 = Challenge(
        id: "push-ups-100", title: "100 push-ups", summary: "Work up to 100+ push-ups in a day, in five sets.",
        symbol: "figure.strengthtraining.functional", exerciseID: ExerciseLibrary.ID.pushUp,
        days: days { (.reps(Int((Double(20 + 3 * ($0 - 1)) / 5).rounded(.up))), 5) },
        helps: "Steady daily volume builds chest, shoulder and arm strength and endurance, and trains your core to hold a straight line.")

    /// 50 squats on day 1 (+5 a day) in 5 sets → 195 on day 30.
    static let squats200 = Challenge(
        id: "squats-200", title: "Squat 200", summary: "Get close to 200 squats a day in 30 days.",
        symbol: "figure.cross.training", exerciseID: ExerciseLibrary.ID.airSquat,
        days: days { (.reps(Int((Double(50 + 5 * ($0 - 1)) / 5).rounded(.up))), 5) },
        helps: "Builds leg endurance and keeps hips and knees moving well, which counts for stairs, lifting and getting up from a chair.")

    // MARK: Sitting challenges (short daily routines that build week by week)

    /// Every 7th day is a rest day; `make` gets the week (0…4) and builds that day's routine.
    private static func routineDays(_ make: (Int) -> [PlannedBlock]) -> [ChallengeDay] {
        (1...length).map { number in
            if number % 7 == 0 { return ChallengeDay(number: number, target: .reps(0), sets: 0, isRest: true) }
            let blocks = make((number - 1) / 7)
            return ChallengeDay(number: number, target: .reps(0), sets: blocks.reduce(0) { $0 + $1.sets.count },
                                isRest: false, blocks: blocks)
        }
    }

    private static func hold(_ id: String, _ seconds: Int, sets: Int = 1) -> PlannedBlock {
        .straightSets(id, count: sets, target: .duration(seconds: seconds), recovery: .rest(10))
    }

    private static func reps(_ id: String, _ count: Int, sets: Int = 1) -> PlannedBlock {
        .straightSets(id, count: sets, target: .reps(count), recovery: .rest(15))
    }

    /// Forward pelvic tilt: stretch the hip flexors, strengthen glutes and deep abs.
    static let pelvicTiltFix = Challenge(
        id: "pelvic-tilt-fix", title: "Pelvic tilt fix",
        summary: "8–12 minutes a day to level a forward-tilted pelvis.",
        symbol: "figure.core.training", exerciseID: "posterior-pelvic-tilt",
        days: routineDays { week in
            [
                reps("posterior-pelvic-tilt", 10 + 2 * week, sets: 2),
                reps("dead-bug", 8 + week, sets: 2),
                reps(week < 2 ? "glute-bridge" : "glute-bridge-march", 12, sets: 2),
                hold("hollow-hold", 15 + 5 * week, sets: 2),
                hold("couch-stretch", 60 + 15 * week),
                hold("hip-flexor-stretch", 60),
            ]
        },
        helps: "Sitting shortens the hip flexors and switches off the glutes and deep abs, which tips the pelvis forward, arches the low back and pushes the belly out. This stretches the front of the hips and strengthens the muscles that pull the pelvis back to level.")

    /// Rounded shoulders and forward head.
    static let postureReset = Challenge(
        id: "posture-reset", title: "Posture reset",
        summary: "Undo rounded shoulders and forward head in 30 days.",
        symbol: "figure.stand", exerciseID: "wall-angels",
        days: routineDays { week in
            [
                reps("chin-tuck", 10 + 2 * week, sets: 2),
                reps("wall-angels", 8 + week, sets: 2),
                reps("chair-back-extension", 8 + week, sets: 2),
                hold("doorway-chest-stretch", 30 + 10 * week, sets: 2),
                hold("thread-the-needle", 40 + 10 * week),
            ]
        },
        helps: "Hours at a screen pull the head forward and round the shoulders, which strains the neck and upper back. This opens the chest, strengthens the upper back and retrains the head to sit over the shoulders.")

    /// Tight hips from sitting.
    static let hipMobility = Challenge(
        id: "hip-mobility", title: "Hip mobility 30",
        summary: "Loosen hips stiffened by sitting, 10 minutes a day.",
        symbol: "figure.flexibility", exerciseID: "hip-90-90",
        days: routineDays { week in
            [
                reps("hip-90-90", 6 + 2 * week, sets: 2),
                hold("deep-squat-hold", 30 + 15 * week, sets: 2),
                hold("pigeon-stretch", 60 + 15 * week),
                hold("couch-stretch", 60),
                hold("single-leg-balance", 30 + 10 * week, sets: 2),
            ]
        },
        helps: "Sitting locks the hips in one position. Moving them through rotation and deep flexion keeps squatting, walking and getting up easy, and takes strain off the knees and low back.")

    /// A desk reset every day.
    static let deskBreaks = Challenge(
        id: "desk-breaks", title: "Desk break habit",
        summary: "Do the 5-minute desk reset every workday for a month.",
        symbol: "figure.walk", exerciseID: "chin-tuck",
        days: routineDays { _ in QuickWorkouts.deskReset.blocks },
        helps: "Long unbroken sitting is linked to stiffness, back pain and poorer health. A short break that moves your neck, shoulders, hips and wrists resets posture and gets the blood moving.")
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
