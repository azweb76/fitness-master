import Foundation

/// Short stand-alone sessions for the Train tab, outside the program.
enum QuickWorkouts {
    static func all(equipment: Set<Equipment>) -> [WorkoutPlan] {
        let dumbbells = equipment.contains(.dumbbells)
        return [
            WorkoutPlan(title: "Quick core · 10 min", blocks: [
                .straightSets(ExerciseLibrary.ID.plank, count: 3, target: .duration(seconds: 40), recovery: .rest(30)),
                .straightSets("side-plank", count: 2, target: .duration(seconds: 30), recovery: .rest(20)),
                .straightSets("dead-bug", count: 3, target: .reps(10), recovery: .rest(30)),
                .straightSets("glute-bridge", count: 2, target: .reps(15), recovery: .rest(30)),
            ]),
            WorkoutPlan(title: dumbbells ? "Quick full body · 15 min" : "Quick bodyweight · 15 min", blocks: [
                .straightSets("jumping-jacks", count: 1, target: .duration(seconds: 60), recovery: .rest(15), section: .warmUp),
                .straightSets(dumbbells ? "goblet-squat" : ExerciseLibrary.ID.airSquat, count: 3, target: .reps(12), recovery: .rest(45)),
                .straightSets(ExerciseLibrary.ID.pushUp, count: 3, target: .reps(10), recovery: .rest(45)),
                .straightSets(dumbbells ? "db-row" : "reverse-lunge", count: 3, target: .reps(10), recovery: .rest(45)),
                .straightSets(ExerciseLibrary.ID.plank, count: 2, target: .duration(seconds: 30), recovery: .rest(30)),
            ]),
            WorkoutPlan(title: "Run / walk · 20 min", blocks: [
                PlannedBlock(ExerciseLibrary.ID.briskWalk, section: .warmUp, sets: [PlannedSet(.duration(seconds: 300))]),
                .straightSets(ExerciseLibrary.ID.easyRun, count: 5, target: .duration(seconds: 60), recovery: .walk(90)),
                PlannedBlock(ExerciseLibrary.ID.briskWalk, section: .coolDown, sets: [PlannedSet(.duration(seconds: 180))]),
            ]),
            WorkoutPlan(title: "Mobility · 10 min", blocks: [
                .straightSets("cat-cow", count: 2, target: .duration(seconds: 60), recovery: .none),
                .straightSets("worlds-greatest-stretch", count: 3, target: .duration(seconds: 60), recovery: .none),
                .straightSets("hip-flexor-stretch", count: 3, target: .duration(seconds: 60), recovery: .none),
            ]),
        ]
    }

    /// Desk-reset, posture and flexibility routines. Everything is bodyweight; the desk ones need no floor.
    static func recovery() -> [WorkoutPlan] {
        func hold(_ id: String, _ seconds: Int, sets: Int = 1, rest: Int = 0) -> PlannedBlock {
            .straightSets(id, count: sets, target: .duration(seconds: seconds), recovery: .rest(rest))
        }
        func reps(_ id: String, _ count: Int, sets: Int = 1, rest: Int = 0) -> PlannedBlock {
            .straightSets(id, count: sets, target: .reps(count), recovery: .rest(rest))
        }
        return [
            WorkoutPlan(title: deskResetTitle, blocks: [
                reps("chin-tuck", 10),
                reps("shoulder-rolls", 10),
                hold("doorway-chest-stretch", 30),
                hold("seated-twist", 40),
                hold("standing-hip-flexor-stretch", 40),
                hold("wrist-stretch", 30),
                reps("glute-squeeze", 15),
                reps("calf-raise", 15),
            ]),
            WorkoutPlan(title: "Posture fix · 8 min", blocks: [
                reps("wall-angels", 10, sets: 2, rest: 15),
                reps("chin-tuck", 10, sets: 2, rest: 10),
                reps("chair-back-extension", 10, sets: 2, rest: 15),
                hold("doorway-chest-stretch", 30, sets: 2, rest: 10),
                hold("neck-side-stretch", 40),
                hold("thread-the-needle", 40, sets: 2),
            ]),
            WorkoutPlan(title: "Flexibility · 15 min", blocks: [
                hold("cat-cow", 60),
                hold("hamstring-stretch", 60, sets: 2),
                hold("quad-stretch", 60, sets: 2),
                hold("pigeon-stretch", 60, sets: 2),
                hold("butterfly-stretch", 60),
                hold("cobra-stretch", 30, sets: 2, rest: 10),
                hold("downward-dog", 30, sets: 2, rest: 10),
                hold("deep-squat-hold", 30, sets: 2, rest: 15),
                hold("childs-pose", 60),
            ]),
            WorkoutPlan(title: "Hips & balance · 10 min", blocks: [
                reps("hip-90-90", 8, sets: 2, rest: 15),
                hold("single-leg-balance", 60, sets: 2, rest: 10),
                hold("deep-squat-hold", 30, sets: 2, rest: 15),
                hold("seated-figure-four", 60),
                hold("hip-flexor-stretch", 60, sets: 2),
            ]),
        ]
    }

    static let deskResetTitle = "Desk reset · 5 min"
    static var deskReset: WorkoutPlan { recovery()[0] }
}
