import Foundation

/// A part of the body that's sore. Workouts swap out exercises that load it.
enum SoreSpot: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case neck, shoulder, elbow, wrist, lowerBack, hip, knee, ankle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .neck: return "Neck"
        case .shoulder: return "Shoulder"
        case .elbow: return "Elbow"
        case .wrist: return "Wrist"
        case .lowerBack: return "Lower back"
        case .hip: return "Hip"
        case .knee: return "Knee"
        case .ankle: return "Ankle"
        }
    }

    var symbol: String {
        switch self {
        case .neck: return "person.crop.circle"
        case .shoulder: return "figure.arms.open"
        case .elbow: return "figure.strengthtraining.functional"
        case .wrist: return "hand.raised"
        case .lowerBack: return "figure.flexibility"
        case .hip: return "figure.walk"
        case .knee: return "figure.step.training"
        case .ankle: return "shoeprints.fill"
        }
    }
}

/// Which joints and areas an exercise loads, for swapping around a sore spot.
/// A rough guide, not a diagnosis: it errs toward swapping.
enum JointLoad {
    static func spots(for exercise: Exercise) -> Set<SoreSpot> {
        let comparableID = RogueEchoMachine.forExercise(exercise.id)?.genericExerciseID ?? exercise.id
        if let listed = table[comparableID] { return listed }
        switch exercise.pattern {
        case .push: return [.shoulder, .elbow]
        case .pull: return [.elbow, .shoulder]
        case .squat: return [.knee, .hip]
        case .hinge: return [.lowerBack, .hip]
        case .lunge: return [.knee, .hip, .ankle]
        case .core: return []
        case .locomotion: return [.ankle]
        case .conditioning: return [.knee, .ankle]
        case .mobility: return []
        }
    }

    private static let table: [String: Set<SoreSpot>] = [
        // Bodyweight and phase 1
        "push-up": [.shoulder, .elbow, .wrist], "incline-push-up": [.shoulder, .wrist],
        "air-squat": [.knee, .hip], "reverse-lunge": [.knee, .hip, .ankle],
        "glute-bridge": [.hip], "glute-bridge-march": [.hip], "single-leg-glute-bridge": [.hip],
        "plank": [.shoulder, .elbow], "side-plank": [.shoulder, .elbow], "hollow-hold": [.lowerBack, .neck],
        "reverse-crunch": [.lowerBack], "dead-bug": [], "bird-dog": [.wrist],
        "crunch": [.neck, .lowerBack], "bicycle-crunch": [.neck, .lowerBack], "superman": [.lowerBack, .neck],
        "goblet-squat": [.knee, .hip], "db-rdl": [.lowerBack, .hip], "db-row": [.elbow, .shoulder],
        "db-floor-press": [.shoulder, .elbow, .wrist], "db-shoulder-press": [.shoulder, .elbow, .neck],
        "db-split-squat": [.knee, .hip, .ankle],
        "barbell-back-squat": [.knee, .hip, .lowerBack, .neck, .shoulder], "barbell-bench-press": [.shoulder, .elbow, .wrist],
        "barbell-deadlift": [.lowerBack, .hip], "lat-pulldown": [.shoulder, .elbow], "seated-cable-row": [.elbow, .lowerBack],
        "leg-press": [.knee, .hip, .lowerBack],
        "wall-sit": [.knee], "step-up": [.knee, .ankle], "lateral-lunge": [.knee, .hip],
        "jump-squat": [.knee, .ankle, .hip], "squat-calf-raise": [.knee, .hip, .ankle], "inverted-row": [.elbow, .shoulder],
        "bench-dip": [.shoulder, .elbow, .wrist], "diamond-push-up": [.shoulder, .elbow, .wrist],
        "pike-push-up": [.shoulder, .wrist, .neck],
        // Dumbbells
        "db-bicep-curl": [.elbow, .wrist], "db-hammer-curl": [.elbow, .wrist], "db-incline-curl": [.elbow, .wrist],
        "db-concentration-curl": [.elbow, .wrist], "db-bench-press": [.shoulder, .elbow, .wrist],
        "db-incline-press": [.shoulder, .elbow, .wrist], "db-fly": [.shoulder, .elbow],
        "db-lateral-raise": [.shoulder], "db-front-raise": [.shoulder], "db-rear-delt-fly": [.lowerBack],
        "db-arnold-press": [.shoulder, .elbow], "db-overhead-triceps": [.elbow, .shoulder],
        "db-skull-crusher": [.elbow], "db-triceps-kickback": [.elbow], "db-shrug": [.neck],
        "db-bent-over-row": [.lowerBack, .elbow], "db-pullover": [.shoulder, .elbow],
        "db-walking-lunge": [.knee, .hip, .ankle], "db-bulgarian-split-squat": [.knee, .hip, .ankle],
        "db-step-up": [.knee, .ankle], "db-sumo-squat": [.knee, .hip], "db-calf-raise": [.ankle],
        "db-farmers-carry": [.wrist], "db-thruster": [.knee, .hip, .shoulder, .wrist],
        "db-renegade-row": [.wrist, .shoulder, .elbow], "db-hip-thrust": [.hip],
        "db-single-leg-rdl": [.lowerBack, .hip, .ankle], "db-russian-twist": [.lowerBack],
        // Barbell
        "barbell-overhead-press": [.shoulder, .elbow], "barbell-row": [.lowerBack, .elbow], "barbell-curl": [.elbow, .wrist],
        "barbell-rdl": [.lowerBack, .hip], "barbell-front-squat": [.knee, .hip, .wrist, .lowerBack],
        "barbell-hip-thrust": [.hip], "barbell-incline-bench": [.shoulder, .elbow, .wrist],
        "close-grip-bench": [.elbow, .wrist, .shoulder], "barbell-skull-crusher": [.elbow],
        "barbell-reverse-lunge": [.knee, .hip, .ankle], "sumo-deadlift": [.lowerBack, .hip],
        "good-morning": [.lowerBack, .hip, .neck],
        // Kettlebell
        "kb-swing": [.lowerBack, .hip], "kb-goblet-squat": [.knee, .hip], "kb-deadlift": [.lowerBack, .hip],
        "kb-turkish-get-up": [.shoulder, .wrist, .hip, .knee], "kb-clean-press": [.shoulder, .elbow, .wrist, .lowerBack],
        "kb-halo": [.shoulder, .neck], "kb-suitcase-carry": [.wrist],
        // Bands, cables and machines
        "band-pull-apart": [], "band-face-pull": [], "cable-face-pull": [], "band-pallof-press": [],
        "band-row": [.elbow], "band-curl": [.elbow, .wrist], "band-triceps-pushdown": [.elbow],
        "band-lateral-walk": [.hip], "hip-abduction-machine": [.hip], "band-chest-press": [.shoulder, .elbow],
        "cable-triceps-pushdown": [.elbow], "cable-curl": [.elbow, .wrist], "preacher-curl": [.elbow, .wrist],
        "cable-fly": [.shoulder, .elbow], "cable-woodchop": [.lowerBack, .shoulder],
        "leg-extension": [.knee], "leg-curl": [.knee], "machine-chest-press": [.shoulder, .elbow],
        "machine-shoulder-press": [.shoulder, .elbow], "machine-calf-raise": [.ankle],
        "assisted-pull-up": [.shoulder, .elbow, .wrist], "pull-up": [.shoulder, .elbow, .wrist],
        "chin-up": [.shoulder, .elbow, .wrist], "hanging-knee-raise": [.shoulder, .wrist], "dead-hang": [.shoulder, .wrist],
        // Rack stations and attachments
        "smith-squat": [.knee, .hip, .lowerBack, .neck], "smith-bench-press": [.shoulder, .elbow, .wrist],
        "smith-incline-press": [.shoulder, .elbow, .wrist], "smith-shoulder-press": [.shoulder, .elbow, .neck],
        "smith-row": [.lowerBack, .elbow], "smith-rdl": [.lowerBack, .hip], "smith-split-squat": [.knee, .hip, .ankle],
        "smith-hip-thrust": [.hip], "smith-calf-raise": [.ankle], "hack-squat": [.knee, .hip, .lowerBack],
        "landmine-press": [.shoulder, .elbow], "landmine-row": [.lowerBack, .elbow], "landmine-squat": [.knee, .hip],
        "landmine-rotation": [.lowerBack, .shoulder], "jammer-press": [.shoulder, .elbow], "jammer-row": [.lowerBack, .elbow],
        "rack-pull": [.lowerBack, .hip], "pin-press": [.shoulder, .elbow, .wrist],
        "banded-back-squat": [.knee, .hip, .lowerBack, .neck, .shoulder], "banded-bench-press": [.shoulder, .elbow, .wrist],
        "dip": [.shoulder, .elbow, .wrist], "dip-support-hold": [.shoulder, .elbow, .wrist],
        "suspension-row": [.elbow, .shoulder], "suspension-push-up": [.shoulder, .elbow, .wrist],
        "suspension-leg-curl": [.hip, .knee], "straight-arm-pulldown": [.shoulder],
        "reverse-grip-pulldown": [.shoulder, .elbow, .wrist], "wide-grip-low-row": [.elbow, .shoulder, .lowerBack],
        "neutral-grip-pulldown": [.shoulder, .elbow], "straight-bar-pushdown": [.elbow, .wrist],
        "cable-front-raise": [.shoulder], "ez-bar-cable-curl": [.elbow], "cable-reverse-curl": [.elbow, .wrist],
        "v-bar-pushdown": [.elbow], "close-grip-pulldown": [.shoulder, .elbow], "close-grip-cable-row": [.elbow, .lowerBack],
        "cable-chest-press": [.shoulder, .elbow], "cable-single-arm-row": [.elbow], "cable-single-arm-pulldown": [.shoulder, .elbow],
        "cable-lateral-raise": [.shoulder], "cable-rear-delt-fly": [.shoulder], "cable-pallof-press": [],
        "seated-cable-shoulder-press": [.shoulder, .elbow], "seated-cable-chest-press": [.shoulder, .elbow],
        "rope-pushdown": [.elbow], "rope-overhead-extension": [.elbow, .shoulder], "rope-hammer-curl": [.elbow, .wrist],
        "cable-crunch": [.lowerBack, .neck], "cable-pull-through": [.lowerBack, .hip], "cable-kickback": [.hip],
        "cable-hip-abduction": [.hip], "cable-assisted-pull-up": [.shoulder, .elbow, .wrist],
        "cable-assisted-dip": [.shoulder, .elbow, .wrist], "plate-front-raise": [.shoulder], "plate-pinch-hold": [.wrist],
        // Cardio
        ExerciseLibrary.ID.briskWalk: [.ankle], ExerciseLibrary.ID.easyRun: [.knee, .ankle, .hip],
        ExerciseLibrary.ID.runWalkTest: [.knee, .ankle, .hip], OutdoorCardio.indoorWalk: [.ankle],
        OutdoorCardio.jogInPlace: [.knee, .ankle], OutdoorCardio.treadmill: [.knee, .ankle, .hip],
        OutdoorCardio.treadmillWalk: [.ankle], OutdoorCardio.treadmillRun: [.knee, .ankle, .hip],
        "jumping-jacks": [.knee, .ankle], "jump-rope": [.ankle, .knee], "high-knees": [.knee, .ankle, .hip],
        "mountain-climbers": [.wrist, .shoulder, .hip], "burpee": [.wrist, .shoulder, .knee, .ankle, .lowerBack],
        LowImpact.stepJacks: [], LowImpact.march: [.hip], LowImpact.stepBackBurpee: [.wrist, .shoulder, .knee, .lowerBack],
        "bike-ride": [], "stationary-bike": [], "air-bike": [], "elliptical": [],
        "rowing-machine": [.lowerBack], "ski-trainer": [.lowerBack, .shoulder],
        "stair-climber": [.knee, .ankle], "hike": [.knee, .ankle], "swim": [.shoulder, .neck],
        // Mobility that puts weight on a joint
        "worlds-greatest-stretch": [.hip], "hip-flexor-stretch": [.knee], "cat-cow": [.wrist],
        "wall-angels": [.shoulder], "calf-raise": [.ankle], "pigeon-stretch": [.knee, .hip], "childs-pose": [.knee],
        "thread-the-needle": [.shoulder], "downward-dog": [.wrist, .shoulder], "deep-squat-hold": [.knee, .hip, .ankle],
        "hip-90-90": [.hip, .knee], "couch-stretch": [.knee, .hip], "single-leg-balance": [.ankle], "quad-stretch": [.knee],
    ]
}

/// Swaps a workout's exercises around sore spots: the closest exercise that goes easy on them
/// (same movement where possible, same muscles, available with the person's equipment), or leaves it out.
enum SoreSpotSwap {
    struct Change: Codable, Hashable, Identifiable, Sendable {
        var id: String { from }
        var from: String
        /// nil when the exercise was left out.
        var to: String?
        var spots: Set<SoreSpot>
    }

    /// Gentler cardio, most familiar first, for when a walk or run has to change.
    private static let cardioPreference = [ExerciseLibrary.ID.briskWalk, "elliptical", "stationary-bike",
                                           OutdoorCardio.indoorWalk, "bike-ride", "rowing-machine"]

    /// Never offered as a stand-in: a test, or something that needs a pool or a trail.
    private static let notSubstitutes: Set<String> = [ExerciseLibrary.ID.runWalkTest, "swim", "hike", "kb-turkish-get-up"]

    static func adjust(_ plan: WorkoutPlan, avoiding spots: Set<SoreSpot>, equipment: Set<Equipment>,
                       library: ExerciseLibrary = .bundled, lowImpact: Bool = false, lowSpinalLoad: Bool = false, allowEmpty: Bool = false) -> (plan: WorkoutPlan, changes: [Change], removedBlocks: [Int]) {
        guard !spots.isEmpty else { return (plan, [], []) }
        var adjusted = plan
        var changes: [String: Change] = [:]
        var used = Set(plan.blocks.map(\.exerciseID))
        var removed: [Int] = []
        for index in adjusted.blocks.indices {
            let id = adjusted.blocks[index].exerciseID
            guard let exercise = library.exercise(id: id) else { continue }
            let hits = JointLoad.spots(for: exercise).intersection(spots)
            guard !hits.isEmpty else { continue }
            if let stand = substitute(for: exercise, avoiding: spots, equipment: equipment, used: used, library: library, lowImpact: lowImpact, lowSpinalLoad: lowSpinalLoad, sameMetric: allowEmpty && plan.interval != nil) {
                adjusted.blocks[index].exerciseID = stand.id
                adjusted.blocks[index].sets = adjusted.blocks[index].sets.map { convert($0, from: exercise, to: stand) }
                used.insert(stand.id)
                changes[id] = Change(from: id, to: stand.id, spots: hits)
            } else {
                removed.append(index)
                changes[id] = Change(from: id, to: nil, spots: hits)
            }
        }
        adjusted.removeAdaptedBlocks(removed)
        // Nothing left to do: keep the workout as it was rather than an empty one.
        guard allowEmpty || !adjusted.blocks.isEmpty else { return (plan, [], []) }
        if !changes.isEmpty { adjusted.id = UUID() }
        let order = plan.blocks.map(\.exerciseID)
        let sorted = changes.values.sorted { (order.firstIndex(of: $0.from) ?? 0) < (order.firstIndex(of: $1.from) ?? 0) }
        return (adjusted, sorted, removed)
    }

    /// The best stand-in that loads none of the sore spots, or nil.
    static func substitute(for exercise: Exercise, avoiding spots: Set<SoreSpot>, equipment: Set<Equipment>,
                           used: Set<String> = [], library: ExerciseLibrary = .bundled, lowImpact: Bool = false,
                           lowSpinalLoad: Bool = false, familiar: Set<String> = [], sameMetric: Bool = false) -> Exercise? {
        let related = relatedPatterns(exercise.pattern)
        let muscles = MuscleMap.muscles(for: exercise)
        let candidates = library.exercises.filter { candidate in
            candidate.id != exercise.id
                && !notSubstitutes.contains(candidate.id)
                && (!lowImpact || !LowImpact.isHighImpact(candidate.id))
                && (!lowSpinalLoad || !LowSpinalLoad.isHigherLoad(candidate.id))
                && (!sameMetric || candidate.metric == exercise.metric)
                && candidate.kind == exercise.kind
                && related.contains(candidate.pattern)
                && candidate.isAvailable(with: equipment)
                && JointLoad.spots(for: candidate).isDisjoint(with: spots)
        }
        func score(_ candidate: Exercise) -> Double {
            var total = familiar.contains(candidate.id) ? 0.5 : 0.0
            if candidate.pattern == exercise.pattern { total += 3 }
            if candidate.metric == exercise.metric { total += 2 }
            if candidate.isWeighted == exercise.isWeighted { total += 1 }
            // Variety for strength work; walking twice in a walk/run session is fine.
            if !sameMetric, candidate.kind == .strength, used.contains(candidate.id) { total -= 2.5 }
            if let rank = cardioPreference.firstIndex(of: candidate.id) {
                total += Double(cardioPreference.count - rank) * 0.1
            }
            let theirs = MuscleMap.muscles(for: candidate)
            total += muscles.reduce(0) { $0 + min($1.value, theirs[$1.key] ?? 0) }
            return total
        }
        return candidates.max { a, b in
            let (sa, sb) = (score(a), score(b))
            return sa != sb ? sa < sb : a.name > b.name
        }
    }

    /// Movement patterns that can stand in for each other.
    private static func relatedPatterns(_ pattern: MovementPattern) -> Set<MovementPattern> {
        switch pattern {
        case .squat, .lunge, .hinge: return [.squat, .lunge, .hinge]
        case .push: return [.push]
        case .pull: return [.pull]
        case .core: return [.core]
        case .locomotion: return [.locomotion]
        case .conditioning: return [.conditioning, .locomotion]
        case .mobility: return [.mobility]
        }
    }

    /// The same set for the stand-in: reps become a timed hold and the other way round when the metric differs.
    static func convert(_ set: PlannedSet, from old: Exercise, to new: Exercise) -> PlannedSet {
        var converted = set
        converted.weight = nil
        guard old.metric != new.metric else { return converted }
        switch (set.target, new.metric) {
        case (.reps(let reps), .duration): converted.target = .duration(seconds: max(20, min(reps * 3, 60)))
        case (.maxReps, .duration): converted.target = .maxDuration
        case (.repsInTime(let seconds), .duration): converted.target = .duration(seconds: seconds)
        case (.duration(let seconds), .reps): converted.target = .reps(max(8, min(seconds / 3, 15)))
        case (.maxDuration, .reps): converted.target = .maxReps
        default: break
        }
        return converted
    }
}
