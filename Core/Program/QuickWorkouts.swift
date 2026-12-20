import Foundation

/// Short stand-alone sessions for the Train tab, outside the program.
enum QuickWorkouts {
    enum Preset: String, Codable, Hashable, Sendable {
        case core, fullBody, runWalk, mobility, shortWalk, justFive
        case deskReset, posture, flexibility, pelvicTilt, hipsBalance

        var isRecovery: Bool {
            switch self {
            case .mobility, .deskReset, .posture, .flexibility, .pelvicTilt, .hipsBalance: true
            default: false
            }
        }
    }

    static func all(equipment: Set<Equipment>) -> [WorkoutPlan] { quickPresets(equipment: equipment).map(\.1) }

    static func quickPresets(equipment: Set<Equipment>) -> [(Preset, WorkoutPlan)] {
        let dumbbells = Equipment.expanding(equipment).contains(.dumbbells)
        return [
            (.core, WorkoutPlan(title: "Quick core · 10 min", blocks: [
                .straightSets(ExerciseLibrary.ID.plank, count: 3, target: .duration(seconds: 40), recovery: .rest(30)),
                .straightSets("side-plank", count: 2, target: .duration(seconds: 30), recovery: .rest(20)),
                .straightSets("dead-bug", count: 3, target: .reps(10), recovery: .rest(30)),
                .straightSets("glute-bridge", count: 2, target: .reps(15), recovery: .rest(30)),
            ])),
            (.fullBody, WorkoutPlan(title: dumbbells ? "Quick full body · 15 min" : "Quick bodyweight · 15 min", blocks: [
                .straightSets("jumping-jacks", count: 1, target: .duration(seconds: 60), recovery: .rest(15), section: .warmUp),
                .straightSets(dumbbells ? "goblet-squat" : ExerciseLibrary.ID.airSquat, count: 3, target: .reps(12), recovery: .rest(45)),
                .straightSets(ExerciseLibrary.ID.pushUp, count: 3, target: .reps(10), recovery: .rest(45)),
                .straightSets(dumbbells ? "db-row" : "reverse-lunge", count: 3, target: .reps(10), recovery: .rest(45)),
                .straightSets(ExerciseLibrary.ID.plank, count: 2, target: .duration(seconds: 30), recovery: .rest(30)),
            ])),
            (.runWalk, WorkoutPlan(title: "Run / walk · 20 min", blocks: [
                PlannedBlock(ExerciseLibrary.ID.briskWalk, section: .warmUp, sets: [PlannedSet(.duration(seconds: 300))]),
                .straightSets(ExerciseLibrary.ID.easyRun, count: 5, target: .duration(seconds: 60), recovery: .walk(90)),
                PlannedBlock(ExerciseLibrary.ID.briskWalk, section: .coolDown, sets: [PlannedSet(.duration(seconds: 180))]),
            ])),
            (.mobility, mobility),
        ]
    }

    static var shortWalk: WorkoutPlan {
        WorkoutPlan(title: String(localized: "Short walk"), blocks: [
            .straightSets(ExerciseLibrary.ID.briskWalk, count: 1, target: .duration(seconds: 900), recovery: .none)
        ])
    }

    static var mobility: WorkoutPlan {
        WorkoutPlan(title: "Mobility · 10 min", blocks: [
            .straightSets("cat-cow", count: 2, target: .duration(seconds: 60), recovery: .none),
            .straightSets("worlds-greatest-stretch", count: 3, target: .duration(seconds: 60), recovery: .none),
            .straightSets("hip-flexor-stretch", count: 3, target: .duration(seconds: 60), recovery: .none),
        ])
    }

    /// Desk-reset, posture and flexibility routines. Everything is bodyweight; the desk ones need no floor.
    static func recovery() -> [WorkoutPlan] { recoveryPresets().map(\.1) }

    static func recoveryPresets() -> [(Preset, WorkoutPlan)] {
        func hold(_ id: String, _ seconds: Int, sets: Int = 1, rest: Int = 0) -> PlannedBlock {
            .straightSets(id, count: sets, target: .duration(seconds: seconds), recovery: .rest(rest))
        }
        func reps(_ id: String, _ count: Int, sets: Int = 1, rest: Int = 0) -> PlannedBlock {
            .straightSets(id, count: sets, target: .reps(count), recovery: .rest(rest))
        }
        return [
            (.deskReset, WorkoutPlan(title: deskResetTitle, blocks: [
                reps("chin-tuck", 10),
                reps("shoulder-rolls", 10),
                hold("doorway-chest-stretch", 30),
                hold("seated-twist", 40),
                hold("standing-hip-flexor-stretch", 40),
                hold("wrist-stretch", 30),
                reps("glute-squeeze", 15),
                reps("calf-raise", 15),
            ])),
            (.posture, WorkoutPlan(title: "Posture fix · 8 min", blocks: [
                reps("wall-angels", 10, sets: 2, rest: 15),
                reps("chin-tuck", 10, sets: 2, rest: 10),
                reps("chair-back-extension", 10, sets: 2, rest: 15),
                hold("doorway-chest-stretch", 30, sets: 2, rest: 10),
                hold("neck-side-stretch", 40),
                hold("thread-the-needle", 40, sets: 2),
            ])),
            (.flexibility, WorkoutPlan(title: "Flexibility · 15 min", blocks: [
                hold("cat-cow", 60),
                hold("hamstring-stretch", 60, sets: 2),
                hold("quad-stretch", 60, sets: 2),
                hold("pigeon-stretch", 60, sets: 2),
                hold("butterfly-stretch", 60),
                hold("cobra-stretch", 30, sets: 2, rest: 10),
                hold("downward-dog", 30, sets: 2, rest: 10),
                hold("deep-squat-hold", 30, sets: 2, rest: 15),
                hold("childs-pose", 60),
            ])),
            (.pelvicTilt, WorkoutPlan(title: "Pelvic tilt fix · 10 min", blocks: [
                reps("posterior-pelvic-tilt", 12, sets: 2, rest: 10),
                reps("dead-bug", 10, sets: 2, rest: 20),
                reps("glute-bridge-march", 12, sets: 2, rest: 20),
                hold("hollow-hold", 20, sets: 2, rest: 20),
                hold("couch-stretch", 60, sets: 2),
                hold("hip-flexor-stretch", 60),
            ])),
            (.hipsBalance, WorkoutPlan(title: "Hips & balance · 10 min", blocks: [
                reps("hip-90-90", 8, sets: 2, rest: 15),
                hold("single-leg-balance", 60, sets: 2, rest: 10),
                hold("deep-squat-hold", 30, sets: 2, rest: 15),
                hold("seated-figure-four", 60),
                hold("hip-flexor-stretch", 60, sets: 2),
            ])),
        ]
    }

    static let deskResetTitle = "Desk reset · 5 min"

    /// What each ready-made routine is for, shown above its exercises.
    static func purpose(of title: String) -> String? {
        let purposes: [String: String] = [
            "Quick core · 10 min": "Core endurance that steadies your spine for lifting, carrying and sitting tall.",
            "Quick full body · 15 min": "A short strength session for legs, push, pull and core when time is tight.",
            "Quick bodyweight · 15 min": "A short strength session for legs, push, pull and core with no equipment.",
            "Run / walk · 20 min": "Builds aerobic fitness with easy run intervals and walk breaks.",
            "Mobility · 10 min": "Loosens the spine and hips; a good warm-up or rest-day session.",
            justFiveTitle: "For days when a full workout feels like too much. Five minutes still counts for your streak, and you can keep going once you've started.",
            deskResetTitle: "Undoes a few hours of sitting: neck, shoulders, chest, hips and wrists, standing up.",
            "Posture fix · 8 min": "For rounded shoulders and a forward head: opens the chest and strengthens the upper back.",
            "Flexibility · 15 min": "A full-body stretch for hamstrings, quads, hips and back. Best after a workout or in the evening.",
            "Pelvic tilt fix · 10 min": "For a forward-tilted pelvis (arched low back, belly pushed out): stretches tight hip flexors and strengthens glutes and deep abs.",
            "Hips & balance · 10 min": "Hip rotation, deep squat and single-leg balance to keep hips mobile and steady.",
        ]
        return purposes[title]
    }
    static var deskReset: WorkoutPlan { recovery()[0] }

    static let justFiveTitle = MotivationStatus.justFiveTitle

    /// A five-minute bodyweight circuit for low-energy days. It still counts toward the streak.
    /// Low impact and sore-spot swaps apply when it starts, like every other workout.
    static var justFive: WorkoutPlan {
        WorkoutPlan(title: justFiveTitle, blocks: [
            .straightSets("jumping-jacks", count: 1, target: .duration(seconds: 30), recovery: .rest(10), section: .warmUp),
            .straightSets(ExerciseLibrary.ID.airSquat, count: 1, target: .reps(12), recovery: .rest(15)),
            .straightSets(ExerciseLibrary.ID.pushUp, count: 1, target: .reps(8), recovery: .rest(15)),
            .straightSets("reverse-lunge", count: 1, target: .reps(10), recovery: .rest(15)),
            .straightSets("glute-bridge", count: 1, target: .reps(12), recovery: .rest(15)),
            .straightSets("mountain-climbers", count: 1, target: .duration(seconds: 30), recovery: .rest(15)),
            .straightSets(ExerciseLibrary.ID.plank, count: 1, target: .duration(seconds: 30), recovery: .none),
        ])
    }
}
