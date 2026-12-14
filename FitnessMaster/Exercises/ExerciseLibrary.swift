import Foundation

/// Bundled exercise catalogue for Phase 1: bodyweight, home dumbbells and walk/run cardio.
struct ExerciseLibrary: Sendable {
    let exercises: [Exercise]
    private let byID: [String: Exercise]

    init(exercises: [Exercise]) {
        self.exercises = exercises
        self.byID = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    static let bundled = ExerciseLibrary(exercises: ExerciseLibrary.phase1)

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
        rest: Int = 0, cues: [String]
    ) -> Exercise {
        Exercise(id: id, name: name, symbol: symbol, kind: .cardio, pattern: pattern,
                 equipment: [], metric: .duration, isWeighted: false,
                 cues: cues, defaultRestSeconds: rest)
    }

    static func mobility(_ id: String, _ name: String, cues: [String]) -> Exercise {
        Exercise(id: id, name: name, symbol: "figure.flexibility", kind: .mobility, pattern: .mobility,
                 equipment: [], metric: .duration, isWeighted: false,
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
                 equipment: [.gym], weighted: true, rest: 120,
                 cues: ["Bar on upper back, brace", "Sit down between your hips", "Drive up through mid-foot"]),
        strength("barbell-bench-press", "Bench press", symbol: "figure.strengthtraining.traditional", pattern: .push,
                 equipment: [.gym], weighted: true, rest: 120,
                 cues: ["Shoulder blades pinched", "Lower bar to mid-chest", "Feet planted, press up"]),
        strength("barbell-deadlift", "Deadlift", symbol: "figure.strengthtraining.traditional", pattern: .hinge,
                 equipment: [.gym], weighted: true, rest: 150,
                 cues: ["Bar over mid-foot", "Flat back, push the floor away", "Lock out with glutes"]),
        strength("lat-pulldown", "Lat pulldown", symbol: "figure.strengthtraining.functional", pattern: .pull,
                 equipment: [.gym], weighted: true, rest: 75,
                 cues: ["Grip just outside shoulders", "Pull bar to upper chest", "Control it back up"]),
        strength("seated-cable-row", "Seated cable row", symbol: "figure.rower", pattern: .pull,
                 equipment: [.gym], weighted: true, rest: 75,
                 cues: ["Tall chest", "Pull handle to your stomach", "Squeeze shoulder blades"]),
        strength("leg-press", "Leg press", symbol: "figure.strengthtraining.traditional", pattern: .squat,
                 equipment: [.gym], weighted: true, rest: 90,
                 cues: ["Feet shoulder-width on the plate", "Lower until knees reach 90°", "Don't lock knees hard"]),

        // Cardio
        cardio(ID.briskWalk, "Brisk walk", symbol: "figure.walk",
               cues: ["Pace where talking takes effort", "Swing arms", "Tall posture"]),
        cardio(ID.easyRun, "Easy run", symbol: "figure.run",
               cues: ["Conversational pace", "Short, quick steps", "Relax shoulders"]),
        cardio(ID.runWalkTest, "12-minute run/walk test", symbol: "figure.run",
               cues: ["Cover as much distance as you can in 12 minutes", "Run, walk, or mix", "Steady effort beats a fast start"]),
        cardio("jumping-jacks", "Jumping jacks", symbol: "figure.mixed.cardio", pattern: .conditioning,
               cues: ["Light on your feet", "Arms fully overhead"]),

        // Mobility (warm-up / cool-down)
        mobility("worlds-greatest-stretch", "World's greatest stretch",
                 cues: ["Lunge forward, hand inside foot", "Rotate chest and reach up", "Alternate sides"]),
        mobility("hip-flexor-stretch", "Hip flexor stretch",
                 cues: ["Half-kneel", "Squeeze back glute", "Shift hips forward gently"]),
        mobility("cat-cow", "Cat-cow",
                 cues: ["On hands and knees", "Round, then arch slowly", "Breathe with each move"]),
    ]
}
