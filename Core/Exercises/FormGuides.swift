import Foundation

/// Form notes for one exercise: what it works, common mistakes, and easier / harder versions.
struct FormGuide: Hashable, Sendable {
    var works: String
    /// Why it's worth doing: what it improves in everyday life (from ExerciseBenefits).
    var helps: String = ""
    var mistakes: [String]
    var easier: String?
    var harder: String?
    var breathing: String?
}

enum FormGuides {
    static func guide(for exerciseID: String) -> FormGuide? {
        if let guide = ExpandedCatalog.guides[exerciseID] { return guide }
        guard var guide = all[exerciseID] else { return nil }
        guide.helps = ExerciseBenefits.helps[exerciseID] ?? ""
        return guide
    }

    /// Web search for a demo video ("<name> proper form"). The app doesn't bundle videos.
    static func demoSearchURL(for exercise: Exercise) -> URL? {
        var components = URLComponents(string: "https://www.youtube.com/results")
        components?.queryItems = [URLQueryItem(name: "search_query", value: "\(exercise.name) proper form")]
        return components?.url
    }

    static let all: [String: FormGuide] = [
        "push-up": FormGuide(
            works: "Chest, shoulders, triceps, core",
            mistakes: ["Hips sagging or piking up", "Elbows flared straight out to the sides", "Half reps that stop short"],
            easier: "Incline push-up on a counter or bench", harder: "Feet raised on a step, or a 3-second lower",
            breathing: "In on the way down, out as you push"),
        "incline-push-up": FormGuide(
            works: "Chest, shoulders, triceps",
            mistakes: ["Head reaching forward before the chest", "Hips bending at the bottom"],
            easier: "Higher surface, like a wall", harder: "Lower surface, then floor push-ups",
            breathing: "In on the way down, out as you push"),
        "air-squat": FormGuide(
            works: "Quads, glutes, hamstrings",
            mistakes: ["Heels lifting", "Knees caving inward", "Chest dropping toward the knees"],
            easier: "Squat to a chair and stand back up", harder: "Goblet squat, or pause 2 seconds at the bottom",
            breathing: "In on the way down, out as you stand"),
        "reverse-lunge": FormGuide(
            works: "Glutes, quads, balance",
            mistakes: ["Front knee collapsing inward", "Short step that drives the front knee far past the toes", "Leaning forward"],
            easier: "Hold a counter for balance", harder: "Hold dumbbells, or a split squat with a pause"),
        "glute-bridge": FormGuide(
            works: "Glutes, hamstrings",
            mistakes: ["Arching the low back instead of squeezing glutes", "Feet too far from the hips"],
            easier: "Smaller range, 2-second hold", harder: "Single-leg bridge or a dumbbell on the hips",
            breathing: "Out as you lift"),
        "plank": FormGuide(
            works: "Core, shoulders",
            mistakes: ["Hips sagging", "Holding your breath", "Shoulders creeping toward the ears"],
            easier: "Knees down, or hands on a bench", harder: "Lift one foot, or reach one arm forward",
            breathing: "Short, steady breaths; keep the brace"),
        "side-plank": FormGuide(
            works: "Obliques, hips, shoulders",
            mistakes: ["Hips dropping toward the floor", "Body rolling forward"],
            easier: "Bottom knee down", harder: "Lift the top leg"),
        "dead-bug": FormGuide(
            works: "Deep core, coordination",
            mistakes: ["Low back lifting off the floor", "Moving too fast"],
            easier: "Move only the legs", harder: "Hold a light dumbbell overhead",
            breathing: "Out as the arm and leg reach away"),
        "goblet-squat": FormGuide(
            works: "Quads, glutes, upper back",
            mistakes: ["Dumbbell drifting away from the chest", "Heels lifting", "Rounding the back at the bottom"],
            easier: "Lighter weight or squat to a box", harder: "Heavier weight, or 3-second lower"),
        "db-rdl": FormGuide(
            works: "Hamstrings, glutes, back",
            mistakes: ["Rounding the back", "Squatting down instead of pushing hips back", "Weights drifting forward"],
            easier: "Lighter weights, smaller range", harder: "Single-leg Romanian deadlift"),
        "db-row": FormGuide(
            works: "Upper back, lats, biceps",
            mistakes: ["Twisting the torso to lift", "Shrugging the shoulder up", "Pulling to the chest instead of the hip"],
            easier: "Lighter weight, pause at the top", harder: "Heavier weight, 3-second lower"),
        "db-floor-press": FormGuide(
            works: "Chest, triceps, shoulders",
            mistakes: ["Elbows flared at 90°", "Bouncing elbows off the floor"],
            easier: "Lighter weights", harder: "Pause with elbows on the floor"),
        "db-shoulder-press": FormGuide(
            works: "Shoulders, triceps, core",
            mistakes: ["Arching the low back", "Pressing forward instead of straight up"],
            easier: "Seated, or one arm at a time", harder: "Standing with heavier weights",
            breathing: "Out as you press"),
        "db-split-squat": FormGuide(
            works: "Quads, glutes, balance",
            mistakes: ["Front heel lifting", "Torso falling forward"],
            easier: "No weights, hold a counter", harder: "Back foot raised on a bench"),
        "barbell-back-squat": FormGuide(
            works: "Quads, glutes, core",
            mistakes: ["Knees caving in", "Chest collapsing at the bottom", "Heels lifting"],
            easier: "Goblet squat", harder: "Add weight slowly; pause squats",
            breathing: "Big breath and brace before each rep"),
        "barbell-bench-press": FormGuide(
            works: "Chest, shoulders, triceps",
            mistakes: ["Bouncing the bar off the chest", "Feet off the floor", "Wrists bent back"],
            easier: "Dumbbell floor press", harder: "Pause the bar on the chest",
            breathing: "In on the way down, out as you press"),
        "barbell-deadlift": FormGuide(
            works: "Hamstrings, glutes, back, grip",
            mistakes: ["Rounding the back", "Bar drifting away from the legs", "Leaning back at the top"],
            easier: "Dumbbell Romanian deadlift", harder: "Add weight slowly",
            breathing: "Brace before each pull"),
        "lat-pulldown": FormGuide(
            works: "Lats, upper back, biceps",
            mistakes: ["Leaning far back", "Pulling behind the neck", "Letting the bar yank you up"],
            easier: "Lighter weight", harder: "Pull-ups or assisted pull-ups"),
        "seated-cable-row": FormGuide(
            works: "Upper back, lats",
            mistakes: ["Rocking the torso", "Shrugging the shoulders"],
            easier: "Lighter weight", harder: "Pause with the handle at your stomach"),
        "leg-press": FormGuide(
            works: "Quads, glutes",
            mistakes: ["Lower back peeling off the pad", "Knees caving in", "Locking the knees hard"],
            easier: "Smaller range", harder: "Single-leg press"),
        "brisk-walk": FormGuide(
            works: "Heart and lungs, legs",
            mistakes: ["Looking down at your feet", "Overstriding"],
            easier: "Flat route, shorter time", harder: "Hills or a faster pace"),
        "easy-run": FormGuide(
            works: "Heart and lungs, legs",
            mistakes: ["Starting too fast", "Long, heavy strides", "Tense shoulders"],
            easier: "Walk breaks every few minutes", harder: "Longer runs before adding speed",
            breathing: "You should be able to speak in short sentences"),
        "run-walk-12min": FormGuide(
            works: "Aerobic fitness test",
            mistakes: ["Sprinting the first minutes and fading"],
            easier: nil, harder: nil,
            breathing: "Settle into a pace you can hold for all 12 minutes"),
        "jumping-jacks": FormGuide(
            works: "Warm-up, heart rate",
            mistakes: ["Landing flat-footed and loud"],
            easier: "Step-jacks (step out instead of jumping)", harder: "Faster, or seal jacks"),
        "worlds-greatest-stretch": FormGuide(
            works: "Hips, upper back, hamstrings",
            mistakes: ["Rushing through the rotation"],
            easier: "Back knee down", harder: "Hold each position for 2 breaths"),
        "hip-flexor-stretch": FormGuide(
            works: "Front of the hips",
            mistakes: ["Arching the low back instead of squeezing the glute"],
            easier: "Pad under the knee, smaller lunge", harder: "Reach the same-side arm overhead"),
        "cat-cow": FormGuide(
            works: "Spine mobility",
            mistakes: ["Moving only the neck"],
            easier: nil, harder: nil,
            breathing: "In as you arch, out as you round"),
        // Desk reset
        "chin-tuck": FormGuide(
            works: "Deep neck muscles; undoes 'screen neck'",
            mistakes: ["Tilting the head down instead of sliding it back"],
            easier: "Do it with your head against a wall", harder: "Lying on your back, lift the head slightly while tucked"),
        "neck-side-stretch": FormGuide(
            works: "Side of the neck, upper traps",
            mistakes: ["Shrugging the other shoulder up", "Pulling hard with the hand"],
            easier: "No hand, just the head's weight", harder: "Reach the free hand toward the floor",
            breathing: "Slow breaths out to relax deeper"),
        "shoulder-rolls": FormGuide(
            works: "Upper back and shoulders; eases desk tension",
            mistakes: ["Tiny, fast circles"],
            easier: "One shoulder at a time", harder: "Hold light weights"),
        "doorway-chest-stretch": FormGuide(
            works: "Chest and front of shoulders; opens hunched posture",
            mistakes: ["Arching the low back", "Elbows above shoulder height"],
            easier: "One arm at a time", harder: "Step a little further through",
            breathing: "Breathe into the stretch"),
        "wall-angels": FormGuide(
            works: "Upper back, shoulder blades, posture",
            mistakes: ["Low back peeling off the wall", "Forcing range that isn't there"],
            easier: "Step feet further from the wall", harder: "Slower, with a 2-second hold at the top"),
        "seated-twist": FormGuide(
            works: "Mid-back rotation",
            mistakes: ["Twisting only the neck", "Slumping"],
            easier: "Smaller turn", harder: "Hold longer and breathe deeper",
            breathing: "Turn a little more on each breath out"),
        "chair-back-extension": FormGuide(
            works: "Upper back extension; counters slouching",
            mistakes: ["Bending from the low back", "Using a rolling chair without brakes"],
            easier: "Smaller lean", harder: "Arms overhead"),
        "wrist-stretch": FormGuide(
            works: "Forearms and wrists; for typing and mouse use",
            mistakes: ["Pulling hard enough to hurt"],
            easier: "Bent elbow", harder: "Prayer and reverse-prayer stretch"),
        "standing-hip-flexor-stretch": FormGuide(
            works: "Front of the hips, tight from sitting",
            mistakes: ["Arching the low back instead of tucking the pelvis"],
            easier: "Shorter stance", harder: "Reach the same-side arm overhead"),
        "glute-squeeze": FormGuide(
            works: "Glutes; wakes them up after sitting",
            mistakes: ["Squeezing the low back instead"],
            easier: "Shorter holds", harder: "Glute bridge on the floor"),
        "calf-raise": FormGuide(
            works: "Calves, ankles, circulation",
            mistakes: ["Bouncing quickly"],
            easier: "Both hands on the desk", harder: "One leg at a time"),
        "seated-figure-four": FormGuide(
            works: "Outer hips and glutes",
            mistakes: ["Rounding the back to reach further"],
            easier: "Just sit with the ankle crossed", harder: "Lean further with a long spine"),

        // Flexibility and balance
        "hamstring-stretch": FormGuide(
            works: "Back of the thighs",
            mistakes: ["Rounding the back", "Locking the knee hard"],
            easier: "Lower step, soft knee", harder: "Higher step",
            breathing: "Ease forward on each breath out"),
        "quad-stretch": FormGuide(
            works: "Front of the thighs and hips",
            mistakes: ["Knee drifting forward or out", "Arching the back"],
            easier: "Strap or towel around the ankle", harder: "Tuck the pelvis for more hip stretch"),
        "pigeon-stretch": FormGuide(
            works: "Glutes and outer hips",
            mistakes: ["Hips tilting to one side", "Forcing the knee"],
            easier: "Pillow under the front hip, or figure-four on your back", harder: "Fold forward over the front leg"),
        "butterfly-stretch": FormGuide(
            works: "Inner thighs, hips",
            mistakes: ["Pushing knees down with the hands", "Slumping"],
            easier: "Feet further from the body", harder: "Heels closer, fold forward"),
        "cobra-stretch": FormGuide(
            works: "Abs, hip flexors, spine extension",
            mistakes: ["Pinching the low back", "Shoulders hunched to the ears"],
            easier: "On forearms (sphinx)", harder: "Straighter arms, if the back feels good"),
        "childs-pose": FormGuide(
            works: "Back, hips, shoulders; calms you down",
            mistakes: ["Holding the breath"],
            easier: "Pillow under the hips", harder: "Walk hands to one side for a side stretch",
            breathing: "Long breaths into the back"),
        "thread-the-needle": FormGuide(
            works: "Upper back rotation, shoulders",
            mistakes: ["Moving the hips instead of the upper back"],
            easier: "Smaller reach", harder: "Top arm reaches overhead"),
        "downward-dog": FormGuide(
            works: "Hamstrings, calves, shoulders",
            mistakes: ["Rounded back to get heels down", "Shoulders sinking to the ears"],
            easier: "Bend the knees", harder: "Lift one leg"),
        "deep-squat-hold": FormGuide(
            works: "Hips, ankles, low back",
            mistakes: ["Heels lifting", "Collapsing the chest"],
            easier: "Hold a doorframe, or heels on a folded towel", harder: "Hands in prayer, elbows pushing knees out"),
        "hip-90-90": FormGuide(
            works: "Hip rotation both ways",
            mistakes: ["Leaning back on the hands the whole time", "Rushing"],
            easier: "Hands behind you for support", harder: "Hands free, chest tall"),
        "single-leg-balance": FormGuide(
            works: "Balance, ankles, hips",
            mistakes: ["Locking the standing knee", "Looking down"],
            easier: "Fingertip on a wall", harder: "Close your eyes, or stand on a pillow"),
        // Pelvic tilt
        "posterior-pelvic-tilt": FormGuide(
            works: "Deep abs and glutes; pelvis control",
            mistakes: ["Pushing with the feet or lifting the hips", "Holding your breath"],
            easier: "Smaller tilt, shorter holds", harder: "Hold the tilt while straightening one leg",
            breathing: "Breathe out as you flatten the back"),
        "couch-stretch": FormGuide(
            works: "Hip flexors and quads, deeper than a kneeling stretch",
            mistakes: ["Arching the low back", "Leaning the torso forward to avoid the stretch"],
            easier: "Knee further from the wall, hands on a chair", harder: "Torso upright, squeeze the glute harder",
            breathing: "Slow breaths; ease in, never force"),
        "hollow-hold": FormGuide(
            works: "Deep abs that hold the pelvis in a neutral tilt",
            mistakes: ["Low back lifting off the floor", "Neck straining forward"],
            easier: "Knees bent, arms by your sides", harder: "Arms overhead, legs lower"),
        "reverse-crunch": FormGuide(
            works: "Lower abs; pulls the pelvis into a posterior tilt",
            mistakes: ["Swinging the legs for momentum", "Dropping the hips back down fast"],
            easier: "Smaller range", harder: "Legs straighter, pause at the top"),
        "glute-bridge-march": FormGuide(
            works: "Glutes and hip stability",
            mistakes: ["Hips dropping or tilting to one side", "Arching the low back"],
            easier: "Regular glute bridge", harder: "Single-leg glute bridge"),
    ]
}
