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
}
