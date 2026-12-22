import Foundation

/// Ready-made starting points for a new custom workout. Each slot lists choices from most to
/// least equipment; the first one the person's equipment allows is used.
struct CustomTemplate: Identifiable, Hashable, Sendable {
    struct Slot: Hashable, Sendable {
        var choices: [String]
        var sets: Int = 3
        var reps: Int? = 10
        var seconds: Int? = nil
        var section: WorkoutSection = .main
        var supersetWithNext = false
        var restSeconds: Int?

    }

    var id: String
    var name: String
    var symbol: String
    var summary: String
    var slots: [Slot]
    var kind: SessionKind?

    func workout(at location: EquipmentLocation, workingWeights: [String: Double] = [:],
                 library: ExerciseLibrary = .bundled) -> CustomWorkout {
        var workout = workout(equipment: location.equipment, workingWeights: workingWeights, library: library)
        workout.equipmentLocationID = location.id
        return workout
    }

    /// A new workout from the template, with weights from the weight finder where known.
    func workout(equipment: Set<Equipment>, workingWeights: [String: Double] = [:],
                 library: ExerciseLibrary = .bundled) -> CustomWorkout {
        let candidates = slots.map { slot -> CustomItem? in
            guard let exercise = slot.choices.lazy.compactMap({ library.exercise(id: $0) })
                .first(where: { $0.isAvailable(with: equipment) }) else { return nil }
            var item = CustomItem(exercise: exercise)
            item.sets = slot.sets
            if let seconds = slot.seconds { item.goal = .seconds(seconds) } else if let reps = slot.reps, exercise.metric == .reps { item.goal = .reps(reps) }
            item.section = slot.section
            if let rest = slot.restSeconds { item.restSeconds = rest }
            if exercise.isWeighted { item.weight = workingWeights[exercise.id] }
            return item
        }
        let items = candidates.indices.compactMap { index -> CustomItem? in
            guard var item = candidates[index] else { return nil }
            if slots[index].supersetWithNext, candidates.indices.contains(index + 1),
               candidates[index + 1]?.resolvedSection == item.resolvedSection {
                item.supersetWithNext = true
            }
            return item
        }
        var workout = CustomWorkout(name: name, items: items, kind: kind)
        workout.normalize()
        return workout
    }
}

enum CustomTemplates {
    private static let warmUp: [CustomTemplate.Slot] = [
        .init(choices: ["jumping-jacks"], sets: 1, seconds: 60, section: .warmUp),
        .init(choices: ["worlds-greatest-stretch"], sets: 1, seconds: 60, section: .warmUp),
    ]
    private static let coolDown: [CustomTemplate.Slot] = [
        .init(choices: ["hip-flexor-stretch"], sets: 1, seconds: 60, section: .coolDown),
        .init(choices: ["childs-pose"], sets: 1, seconds: 60, section: .coolDown),
    ]

    static let all: [CustomTemplate] = [
        CustomTemplate(id: "full-body", name: "Full body", symbol: "figure.strengthtraining.traditional",
                       summary: "Squat, push, hinge, pull and core",
                       slots: warmUp + [
                           .init(choices: ["barbell-back-squat", "goblet-squat", "air-squat"]),
                           .init(choices: ["barbell-bench-press", "db-bench-press", "db-floor-press", "push-up"]),
                           .init(choices: ["barbell-rdl", "db-rdl", "glute-bridge"]),
                           .init(choices: ["seated-cable-row", "db-row", "band-row", "inverted-row"]),
                           .init(choices: ["plank"], sets: 2, seconds: 45),
                       ] + coolDown),
        CustomTemplate(id: "upper", name: "Upper body", symbol: "figure.arms.open",
                       summary: "Chest, back, shoulders and arms",
                       slots: warmUp + [
                           .init(choices: ["db-bench-press", "barbell-bench-press", "db-floor-press", "push-up"]),
                           .init(choices: ["db-row", "seated-cable-row", "band-row", "inverted-row"]),
                           .init(choices: ["db-shoulder-press", "machine-shoulder-press", "pike-push-up"]),
                           .init(choices: ["lat-pulldown", "pull-up", "band-pull-apart", "superman"]),
                           .init(choices: ["db-bicep-curl", "cable-curl", "band-curl"], supersetWithNext: true),
                           .init(choices: ["db-overhead-triceps", "cable-triceps-pushdown", "bench-dip"]),
                       ] + coolDown),
        CustomTemplate(id: "lower", name: "Legs", symbol: "figure.step.training",
                       summary: "Legs and glutes",
                       slots: warmUp + [
                           .init(choices: ["barbell-back-squat", "goblet-squat", "air-squat"]),
                           .init(choices: ["barbell-rdl", "db-rdl", "single-leg-glute-bridge"]),
                           .init(choices: ["db-bulgarian-split-squat", "db-split-squat", "reverse-lunge"]),
                           .init(choices: ["db-hip-thrust", "glute-bridge"]),
                           .init(choices: ["db-calf-raise", "calf-raise"], reps: 15),
                       ] + coolDown),
        CustomTemplate(id: "push", name: "Push", symbol: "figure.strengthtraining.functional",
                       summary: "Chest, shoulders and triceps",
                       slots: warmUp + [
                           .init(choices: ["barbell-bench-press", "db-bench-press", "db-floor-press", "push-up"]),
                           .init(choices: ["db-incline-press", "incline-push-up"]),
                           .init(choices: ["db-shoulder-press", "pike-push-up"]),
                           .init(choices: ["db-lateral-raise", "band-pull-apart"], reps: 12, supersetWithNext: true),
                           .init(choices: ["db-overhead-triceps", "cable-triceps-pushdown", "diamond-push-up"]),
                       ] + coolDown),
        CustomTemplate(id: "pull", name: "Pull", symbol: "figure.rower",
                       summary: "Back and biceps",
                       slots: warmUp + [
                           .init(choices: ["pull-up", "lat-pulldown", "band-row", "inverted-row"]),
                           .init(choices: ["db-row", "seated-cable-row", "band-row", "superman"]),
                           .init(choices: ["db-rear-delt-fly", "cable-face-pull", "band-face-pull", "band-pull-apart"], reps: 12),
                           .init(choices: ["db-bicep-curl", "cable-curl", "band-curl"], supersetWithNext: true),
                           .init(choices: ["db-hammer-curl", "band-curl"]),
                       ] + coolDown),
        CustomTemplate(id: "arms", name: "Arms", symbol: "dumbbell.fill",
                       summary: "Biceps and triceps supersets",
                       slots: [
                           .init(choices: ["db-bicep-curl", "barbell-curl", "band-curl"], supersetWithNext: true),
                           .init(choices: ["db-overhead-triceps", "cable-triceps-pushdown", "bench-dip"]),
                           .init(choices: ["db-hammer-curl", "cable-curl", "band-curl"], supersetWithNext: true),
                           .init(choices: ["db-triceps-kickback", "band-triceps-pushdown", "diamond-push-up"]),
                       ]),
        CustomTemplate(id: "hiit", name: "HIIT", symbol: "figure.highintensity.intervaltraining",
                       summary: "Timed cardio intervals",
                       slots: warmUp + [
                           .init(choices: ["air-bike", "rowing-machine", "ski-trainer", "stationary-bike", "elliptical",
                                           "treadmill-run", "high-knees", "step-jacks"], sets: 6, seconds: 30, restSeconds: 60)
                       ] + coolDown, kind: .hiit),
        CustomTemplate(id: "core", name: "Core", symbol: "figure.core.training",
                       summary: "Abs, obliques and low back",
                       slots: [
                           .init(choices: ["plank"], sets: 3, seconds: 45),
                           .init(choices: ["dead-bug"]),
                           .init(choices: ["side-plank"], sets: 2, seconds: 30),
                           .init(choices: ["bicycle-crunch"], reps: 20),
                           .init(choices: ["bird-dog"]),
                       ]),
    ]
}
