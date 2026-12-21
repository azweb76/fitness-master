import Foundation

/// Bundled exercise catalogue for Phase 1: bodyweight, home dumbbells and walk/run cardio.
struct ExerciseLibrary: Sendable {
    let exercises: [Exercise]
    private let byID: [String: Exercise]

    init(exercises: [Exercise], legacyExercises: [Exercise] = []) {
        self.exercises = exercises
        self.byID = Dictionary((exercises + legacyExercises).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    static let bundled = ExerciseLibrary(exercises: ExerciseLibrary.phase1 + ExpandedCatalog.exercises,
                                         legacyExercises: ExerciseLibrary.legacyExercises)

    func exercise(id: String) -> Exercise? { byID[id] }

    func available(with owned: Set<Equipment>) -> [Exercise] {
        exercises.filter { $0.isAvailable(with: owned) }
    }

    func exercises(kind: ExerciseKind) -> [Exercise] {
        exercises.filter { $0.kind == kind }
    }

    func exercises(pattern: MovementPattern) -> [Exercise] {
        exercises.filter { $0.pattern == pattern }
    }
}

// MARK: - Well-known IDs (benchmark + programs)

extension ExerciseLibrary {
    enum ID {
        static let pushUp = "push-up"
        static let plank = "plank"
        static let airSquat = "air-squat"
        static let briskWalk = "brisk-walk"
        static let easyRun = "easy-run"
        static let runWalkTest = "run-walk-12min"
    }
}

// MARK: - Phase 1 catalogue

private extension ExerciseLibrary {
    static func strength(
        _ id: String, _ name: String, symbol: String, pattern: MovementPattern,
        equipment: Set<Equipment> = [], metric: ExerciseMetric = .reps,
        weighted: Bool = false, rest: Int = 60, cues: [String]
    ) -> Exercise {
        Exercise(id: id, name: name, symbol: symbol, kind: .strength, pattern: pattern,
                 equipment: equipment, metric: metric, isWeighted: weighted,
                 cues: cues, defaultRestSeconds: rest)
    }

    static func cardio(
        _ id: String, _ name: String, symbol: String, pattern: MovementPattern = .locomotion,
        equipment: Set<Equipment> = [], rest: Int = 0, cues: [String]
    ) -> Exercise {
        Exercise(id: id, name: name, symbol: symbol, kind: .cardio, pattern: pattern,
                 equipment: equipment, metric: .duration, isWeighted: false,
                 cues: cues, defaultRestSeconds: rest)
    }

    /// Resolve old workout plans and logs by ID without offering these entries for new workouts.
    static let legacyExercises = [
        cardio(ID.runWalkTest, "12-minute run/walk test", symbol: "figure.run",
               cues: ["Cover as much distance as you can in 12 minutes", "Run, walk, or mix", "Steady effort beats a fast start"]),
        cardio(OutdoorCardio.treadmill, "Treadmill walk or run", symbol: "figure.run", equipment: [.treadmill],
               cues: ["Walk or jog at the pace your plan calls for", "Stand tall, hands off the rails"])
    ]

    static func mobility(_ id: String, _ name: String, symbol: String = "figure.flexibility",
                         metric: ExerciseMetric = .duration, cues: [String]) -> Exercise {
        Exercise(id: id, name: name, symbol: symbol, kind: .mobility, pattern: .mobility,
                 equipment: [], metric: metric, isWeighted: false,
                 cues: cues, defaultRestSeconds: 0)
    }

    static let phase1: [Exercise] = [
        // Bodyweight strength
        strength(ID.pushUp, "Push-up", symbol: "figure.strengthtraining.functional", pattern: .push,
                 cues: ["Hands under shoulders", "Body in one straight line", "Chest to a fist's height from the floor"]),
        strength("incline-push-up", "Incline push-up", symbol: "figure.strengthtraining.functional", pattern: .push,
                 cues: ["Hands on a counter or sturdy chair", "Lower chest to the edge", "Keep hips in line"]),
        strength(ID.airSquat, "Bodyweight squat", symbol: "figure.cross.training", pattern: .squat,
                 cues: ["Feet shoulder-width", "Sit back and down to parallel", "Knees track over toes"]),
        strength("reverse-lunge", "Reverse lunge", symbol: "figure.step.training", pattern: .lunge,
                 cues: ["Step back, both knees to 90°", "Front heel stays down", "Alternate legs"]),
        strength("glute-bridge", "Glute bridge", symbol: "figure.core.training", pattern: .hinge,
                 cues: ["Feet flat, knees bent", "Drive hips up, squeeze glutes", "Pause one second at the top"]),
        strength(ID.plank, "Plank", symbol: "figure.core.training", pattern: .core, metric: .duration, rest: 45,
                 cues: ["Elbows under shoulders", "Squeeze glutes and brace", "Don't let hips sag"]),
        strength("hollow-hold", "Hollow hold", symbol: "figure.core.training", pattern: .core, metric: .duration, rest: 30,
                 cues: ["Low back pressed into the floor", "Lift shoulders and legs a few inches", "Bend knees to make it easier"]),
        strength("reverse-crunch", "Reverse crunch", symbol: "figure.core.training", pattern: .core, rest: 30,
                 cues: ["On your back, knees bent at 90°", "Curl hips off the floor toward your ribs", "Lower slowly, no swinging"]),
        strength("glute-bridge-march", "Glute bridge march", symbol: "figure.strengthtraining.functional", pattern: .hinge, rest: 45,
                 cues: ["Hold a bridge with hips level", "Lift one knee, then the other", "Don't let the hips drop or twist"]),
        strength("side-plank", "Side plank", symbol: "figure.core.training", pattern: .core, metric: .duration, rest: 30,
                 cues: ["Elbow under shoulder", "Hips high", "Switch sides each set"]),
        strength("dead-bug", "Dead bug", symbol: "figure.core.training", pattern: .core, rest: 45,
                 cues: ["Low back pressed to floor", "Extend opposite arm and leg", "Move slowly"]),

        // Dumbbell strength
        strength("goblet-squat", "Goblet squat", symbol: "dumbbell.fill", pattern: .squat,
                 equipment: [.dumbbells], weighted: true, rest: 90,
                 cues: ["Hold one dumbbell at chest", "Elbows inside knees at the bottom", "Stand tall"]),
        strength("db-rdl", "Dumbbell Romanian deadlift", symbol: "dumbbell.fill", pattern: .hinge,
                 equipment: [.dumbbells], weighted: true, rest: 90,
                 cues: ["Soft knees", "Push hips back, flat back", "Weights close to legs"]),
        strength("db-row", "One-arm dumbbell row", symbol: "dumbbell.fill", pattern: .pull,
                 equipment: [.dumbbells], weighted: true, rest: 60,
                 cues: ["Brace on a bench or chair", "Pull elbow to hip", "Switch arms each set"]),
        strength("db-floor-press", "Dumbbell floor press", symbol: "dumbbell.fill", pattern: .push,
                 equipment: [.dumbbells], weighted: true, rest: 90,
                 cues: ["Lie on floor, knees bent", "Lower until upper arms touch floor", "Press up together"]),
        strength("db-shoulder-press", "Dumbbell shoulder press", symbol: "dumbbell.fill", pattern: .push,
                 equipment: [.dumbbells], weighted: true, rest: 75,
                 cues: ["Brace core", "Press overhead without arching", "Lower to shoulder height"]),
        strength("db-split-squat", "Dumbbell split squat", symbol: "dumbbell.fill", pattern: .lunge,
                 equipment: [.dumbbells], weighted: true, rest: 75,
                 cues: ["Staggered stance", "Back knee toward floor", "Switch legs each set"]),

        // Gym (barbell / machines)
        strength("barbell-back-squat", "Barbell back squat", symbol: "figure.strengthtraining.traditional", pattern: .squat,
                 equipment: [.barbell, .barbellRack], weighted: true, rest: 120,
                 cues: ["Bar on upper back, brace", "Sit down between your hips", "Drive up through mid-foot"]),
        strength("barbell-bench-press", "Bench press", symbol: "figure.strengthtraining.traditional", pattern: .push,
                 equipment: [.barbell, .barbellRack, .bench], weighted: true, rest: 120,
                 cues: ["Shoulder blades pinched", "Lower bar to mid-chest", "Feet planted, press up"]),
        strength("barbell-deadlift", "Deadlift", symbol: "figure.strengthtraining.traditional", pattern: .hinge,
                 equipment: [.barbell], weighted: true, rest: 150,
                 cues: ["Bar over mid-foot", "Flat back, push the floor away", "Lock out with glutes"]),
        strength("lat-pulldown", "Lat pulldown", symbol: "figure.strengthtraining.functional", pattern: .pull,
                 equipment: [.cableMachine], weighted: true, rest: 75,
                 cues: ["Grip just outside shoulders", "Pull bar to upper chest", "Control it back up"]),
        strength("seated-cable-row", "Seated cable row", symbol: "figure.rower", pattern: .pull,
                 equipment: [.cableMachine], weighted: true, rest: 75,
                 cues: ["Tall chest", "Pull handle to your stomach", "Squeeze shoulder blades"]),
        strength("leg-press", "Leg press", symbol: "figure.strengthtraining.traditional", pattern: .squat,
                 equipment: [.legPress], weighted: true, rest: 90,
                 cues: ["Feet shoulder-width on the plate", "Lower until knees reach 90°", "Don't lock knees hard"]),

        // Cardio
        cardio(ID.briskWalk, "Walk", symbol: "figure.walk",
               cues: ["Walk at the pace your workout calls for", "Swing your arms naturally", "Keep a tall posture"]),
        cardio(ID.easyRun, "Run", symbol: "figure.run",
               cues: ["Run at the pace your workout calls for", "Use short, quick steps", "Relax your shoulders"]),
        cardio("jumping-jacks", "Jumping jacks", symbol: "figure.mixed.cardio", pattern: .conditioning,
               cues: ["Light on your feet", "Arms fully overhead"]),

        // Mobility (warm-up / cool-down)
        mobility("worlds-greatest-stretch", "World's greatest stretch",
                 cues: ["Lunge forward, hand inside foot", "Rotate chest and reach up", "Alternate sides"]),
        mobility("hip-flexor-stretch", "Hip flexor stretch",
                 cues: ["Half-kneel", "Squeeze back glute", "Shift hips forward gently"]),
        mobility("cat-cow", "Cat-cow",
                 cues: ["On hands and knees", "Round, then arch slowly", "Breathe with each move"]),

        // Desk reset: undo hours of sitting. Standing or in a chair, no floor needed.
        mobility("chin-tuck", "Chin tucks", symbol: "person.crop.circle", metric: .reps,
                 cues: ["Sit or stand tall", "Glide your chin straight back (make a double chin)", "Hold 2 seconds, release"]),
        mobility("neck-side-stretch", "Neck side stretch", symbol: "person.crop.circle",
                 cues: ["Ear toward shoulder", "Keep the other shoulder down", "Half the time on each side"]),
        mobility("shoulder-rolls", "Shoulder rolls", symbol: "figure.stand", metric: .reps,
                 cues: ["Shrug up, roll back and down", "Big, slow circles", "Finish with shoulders down and back"]),
        mobility("doorway-chest-stretch", "Doorway chest stretch", symbol: "figure.stand",
                 cues: ["Forearms on the door frame, elbows at shoulder height", "Step through gently", "Feel it across the chest"]),
        mobility("wall-angels", "Wall angels", symbol: "figure.stand", metric: .reps,
                 cues: ["Back, head and arms against a wall", "Slide arms up and down slowly", "Keep the low back touching"]),
        mobility("seated-twist", "Seated twist", symbol: "figure.mind.and.body",
                 cues: ["Sit tall, feet flat", "Rotate from the mid-back, hand on the chair", "Half the time each way"]),
        mobility("chair-back-extension", "Chair back extension", symbol: "figure.mind.and.body", metric: .reps,
                 cues: ["Hands behind head, upper back on the chair top", "Lean back over the chair", "Return slowly"]),
        mobility("wrist-stretch", "Wrist stretches", symbol: "hand.raised",
                 cues: ["Arm straight, palm up, pull fingers back gently", "Then palm down", "Switch hands halfway"]),
        mobility("standing-hip-flexor-stretch", "Standing hip flexor stretch", symbol: "figure.walk",
                 cues: ["Staggered stance, tuck your pelvis", "Squeeze the back glute", "Half the time on each side"]),
        mobility("glute-squeeze", "Standing glute squeezes", symbol: "figure.stand", metric: .reps,
                 cues: ["Stand tall", "Squeeze glutes hard for 2 seconds", "Wakes up hips after sitting"]),
        mobility("calf-raise", "Calf raises", symbol: "figure.stand", metric: .reps,
                 cues: ["Hold the desk for balance", "Rise onto your toes", "Lower slowly"]),
        mobility("seated-figure-four", "Seated figure-four stretch", symbol: "figure.mind.and.body",
                 cues: ["Ankle on the opposite knee", "Lean forward with a straight back", "Half the time on each side"]),

        // Flexibility and balance
        mobility("hamstring-stretch", "Hamstring stretch",
                 cues: ["Heel on a low step, leg straight", "Hinge forward from the hips", "Half the time on each side"]),
        mobility("quad-stretch", "Standing quad stretch", symbol: "figure.stand",
                 cues: ["Hold a wall, pull heel to glute", "Knees together, hips forward", "Half the time on each side"]),
        mobility("pigeon-stretch", "Pigeon stretch", symbol: "figure.yoga",
                 cues: ["Front shin across, back leg long", "Square the hips", "Half the time on each side"]),
        mobility("butterfly-stretch", "Butterfly stretch", symbol: "figure.mind.and.body",
                 cues: ["Soles together, sit tall", "Let knees drop", "Lean forward gently"]),
        mobility("cobra-stretch", "Cobra stretch", symbol: "figure.yoga",
                 cues: ["Lie face down, hands under shoulders", "Press chest up, hips down", "Shoulders away from ears"]),
        mobility("childs-pose", "Child's pose", symbol: "figure.yoga",
                 cues: ["Knees wide, hips to heels", "Reach arms forward", "Breathe into your back"]),
        mobility("thread-the-needle", "Thread the needle", symbol: "figure.yoga",
                 cues: ["On hands and knees", "Slide one arm under, shoulder to floor", "Half the time on each side"]),
        mobility("downward-dog", "Downward dog", symbol: "figure.yoga",
                 cues: ["Hips high, hands pressing", "Heels toward the floor", "Pedal the feet to start"]),
        mobility("deep-squat-hold", "Deep squat hold", symbol: "figure.cross.training",
                 cues: ["Feet a bit wider than hips", "Sink low, chest up", "Hold a doorframe if needed"]),
        mobility("hip-90-90", "90/90 hip switches", symbol: "figure.flexibility", metric: .reps,
                 cues: ["Sit with both knees bent at 90°", "Rotate both knees to the other side", "Sit tall, move slowly"]),
        // Pelvic tilt: stretch the front of the hips, strengthen glutes and deep abs
        mobility("posterior-pelvic-tilt", "Pelvic tilts", symbol: "figure.core.training", metric: .reps,
                 cues: ["Lie on your back, knees bent", "Flatten your low back into the floor by tucking the tailbone",
                        "Hold 3 seconds, relax, repeat"]),
        mobility("couch-stretch", "Couch stretch", symbol: "figure.flexibility",
                 cues: ["Back knee on a cushion against a wall or couch, shin up it", "Front foot forward, tuck the pelvis",
                        "Squeeze the back glute; half the time on each side"]),
        mobility("single-leg-balance", "Single-leg balance", symbol: "figure.stand",
                 cues: ["Stand on one foot, soft knee", "Eyes on a fixed point", "Half the time on each side"]),
    ]
}
