import Foundation

/// A provider-independent exchange format. Parsed data becomes new local objects, with fresh IDs.
struct AITrainingDraft {
    enum Mode: Equatable, Sendable {
        case workout
        case plan
    }

    var workouts: [CustomWorkout]
    var plan: CustomTrainingPlan?

    struct Reply: Codable {
        let version: Int
        let workouts: [Workout]
        let plan: Plan?
    }

    struct Workout: Codable {
        let key: String
        let name: String
        let locationID: String
        let blocks: [Block]
        var zoneTwo: ZoneTwoWorkout?

        var mainExerciseIDs: Set<String> {
            if let zoneTwo { return [zoneTwo.exerciseID] }
            return Set(blocks.filter { $0.section == .main }.flatMap { $0.exercises.map(\.id) })
        }
    }

    struct ZoneTwoWorkout: Codable, Equatable {
        let exerciseID: String
        let minutes: Int
        let rpe: Int?

        private static let preparationSeconds = ZoneTwo.warmUpSeconds + ZoneTwo.coolDownSeconds
        static let minutesRange = (preparationSeconds / 60 + 1)...((CustomItem.secondsRange.upperBound + preparationSeconds) / 60)
    }

    struct Block: Codable, Equatable {
        let section: WorkoutSection
        let rounds: Int
        let restSeconds: Int
        let superset: Bool
        let exercises: [Movement]
    }

    struct Movement: Codable, Equatable {
        let id: String
        let reps: Int?
        let seconds: Int?
        let rpe: [Int?]?
        var heartRateZone: Int?
    }

    struct Plan: Codable {
        let name: String
        let days: Int?
        let weekdays: [String: [String]]
    }

    struct DraftError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

    static func requiredEquipment(for exercise: Exercise) -> Set<Equipment> {
        // Keep equipment-free indoor stand-ins available outside the AI draft flow.
        switch exercise.id {
        case OutdoorCardio.indoorWalk, OutdoorCardio.jogInPlace:
            return exercise.equipment.union([.treadmill])
        default:
            return exercise.equipment
        }
    }

    static func allows(_ exercise: Exercise, at location: EquipmentLocation) -> Bool {
        Equipment.missing(requiredEquipment(for: exercise), from: location.equipment).isEmpty
    }

    static func eligibleExercises(at location: EquipmentLocation, profile: TrainingProfile,
                                  library: ExerciseLibrary = .bundled) -> [Exercise] {
        library.exercises.filter {
            allows($0, at: location) && profile.movementFlags(forExercise: $0.id).isEmpty &&
                JointLoad.spots(for: $0).isDisjoint(with: profile.soreSpots)
        }
    }

    static func equipmentDescription(_ inventory: Set<Equipment>) -> String {
        let equipment = Equipment.inventoryOptions.filter { inventory.contains($0) }
        return equipment.isEmpty ? "none (bodyweight only)" : equipment.map(\.displayName).joined(separator: ", ")
    }

    static let supersetGuidance = """
    Use two complementary exercises for a typical superset, preferably with a shared setup.
    One round is one set of each exercise in order, with no scheduled rest between exercises and rest after the last one.
    Keep heavy primary lifts standalone unless the request specifically asks to pair them.
    """

    static var cardioGuidance: String {
        """
        For cardio, suggest a heart-rate zone or RPE from 1–10 for the main work. Include both if requested and honor the person’s specified effort. Use RPE for short intervals or when the person prefers training without heart rate.
        Prefer Arizona Fit’s built-in Zone 2 workout for steady, easy aerobic sessions when it matches the activity, effort, and time. Choose an exercise marked Zone 2 eligible and set the total minutes (\(ZoneTwoWorkout.minutesRange.lowerBound)–\(ZoneTwoWorkout.minutesRange.upperBound)), including the \(ZoneTwo.warmUpSeconds / 60)-minute warm-up and \(ZoneTwo.coolDownSeconds / 60)-minute cool-down.
        Use exercise blocks for intervals or sessions that mix cardio and strength.
        """
    }

    static let rotationGuidance = """
    Give the plan variety across training days. When a workout repeats over multiple weeks, provide two distinct options for that weekday when equipment and goals allow, unless the person asks to repeat the same workout. Change an exercise, movement angle, or cardio format while keeping the day’s training goal, equipment location, and time limit. Keep key exercises consistent where useful for tracking progress. Schedule one option per occurrence and cycle through the options in order.
    """

    static func exerciseContext(_ exercise: Exercise) -> String {
        let equipment = equipmentDescription(requiredEquipment(for: exercise))
        let muscles = MuscleMap.muscles(for: exercise).filter { $0.value >= 1 }.keys.map(\.title).sorted()
        let work = muscles.isEmpty ? exercise.pattern.rawValue : "\(exercise.pattern.rawValue), \(muscles.joined(separator: ", "))"
        let zoneTwo = ZoneTwo.candidates.contains(exercise.id) ? "; Zone 2 eligible" : ""
        return "gear: \(equipment); movement: \(work)\(zoneTwo)"
    }

    static func prompt(for request: String, mode: Mode, locations: [EquipmentLocation],
                       profile: TrainingProfile, library: ExerciseLibrary = .bundled) -> String {
        let catalogs = locations.map { location in
            (location: location, exercises: library.exercises.filter { allows($0, at: location) })
        }
        let catalog = catalogs.map { location, exercises in
            let movements = exercises.map { exercise in
                let name = OutdoorCardio.outdoorIDs.contains(exercise.id) ? "\(exercise.name) (outdoor)" : exercise.name
                return "\(exercise.id) | \(name) | \(exercise.metric == .reps ? "reps" : "seconds") | \(exercise.kind.rawValue) | \(exerciseContext(exercise))"
            }
            return "Location ID: \(location.id) (\(location.displayName))\nAvailable equipment: \(equipmentDescription(location.equipment))\n" +
                movements.joined(separator: "\n")
        }.joined(separator: "\n\n")
        let resultPlan = mode == .plan
            ? #"{"name":"Example plan","days":null,"weekdays":{"monday":["a"]}}"#
            : "null"
        let example: String
        if let entry = catalogs.first(where: { !$0.exercises.isEmpty }),
           let exercise = entry.exercises.first(where: { $0.metric == .reps }) ?? entry.exercises.first {
            let target = exercise.metric == .reps ? #""reps":10"# : #""seconds":60"#
            example = """
            Format example:
            {"version":1,"workouts":[{"key":"a","name":"Example workout","locationID":"\(entry.location.id)","blocks":[{"section":"main","rounds":3,"restSeconds":60,"superset":false,"exercises":[{"id":"\(exercise.id)",\(target)}]}]}],"plan":\(resultPlan)}

            """
        } else {
            example = ""
        }
        let scope = mode == .plan
            ? """
              Return a plan and the new workouts it uses. Use lowercase weekday names. Each weekday array lists workout keys in rotation order, for example ["upper-a","upper-b"]. Omit rest days. Set days to null for an ongoing plan or a positive number of calendar days for a fixed plan.
              \(rotationGuidance)
              """
            : "Return exactly one workout and set plan to null."
        return """
        Create a draft for Arizona Fit. Reply with one JSON object and no extra text.
        Request: \(request)
        \(scope)
        Preferences: low impact \(profile.lowImpact ? "on" : "off"), low spinal load \(profile.lowSpinalLoad ? "on" : "off").
        Use only the locations listed below. For each workout, use only the exact exercise IDs listed under that workout's location. Use unique workout keys.
        Each list reflects the equipment at that location. Exercises marked outdoor are done outdoors. If a requested exercise is unavailable, replace it with a suitable option with a similar training purpose from the same location's list. Keep the planned workout and training day in place.
        For workouts using exercise blocks, section must be warmUp, main, or coolDown. Include a main block. Each block has 1–10 rounds and 0–600 restSeconds. A standalone block has one exercise; a superset block can contain multiple exercises and rests after each round.
        \(supersetGuidance)
        \(cardioGuidance)
        For a built-in Zone 2 workout, use "blocks":[] and "zoneTwo":{"exerciseID":"approved-id","minutes":30} on the workout. Optional rpe inside zoneTwo is one integer from 1–10 for the steady part.
        Otherwise, use exactly one target per exercise, reps (1–100) or seconds (5–3600), matching the catalog. For cardio exercises only, optional rpe is an array of one integer from 1–10 or null per round.
        Use heartRateZone (1–5) on cardio exercises only.
        \(example)
        Available exercises by location (ID | name | target | kind | details):
        \(catalog)
        """
    }

    static func parse(_ response: String, mode: Mode, profile: TrainingProfile,
                      allowedLocationIDs: Set<String>, library: ExerciseLibrary = .bundled) throws -> Self {
        guard response.utf8.count <= 256_000 else {
            throw DraftError(message: String(localized: "The AI reply is too large. Ask for a shorter draft."))
        }
        let text = response.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = text.split(whereSeparator: \.isNewline)
        let json = lines.first?.hasPrefix("```") == true && lines.last == "```"
            ? lines.dropFirst().dropLast().joined(separator: "\n") : text
        let reply: Reply
        do {
            reply = try JSONDecoder().decode(Reply.self, from: Data(json.utf8))
        } catch let error as DecodingError {
            let path: String
            switch error {
            case .keyNotFound(let key, let context):
                path = (context.codingPath + [key]).map(\.stringValue).joined(separator: ".")
            case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
                path = context.codingPath.map(\.stringValue).joined(separator: ".")
            @unknown default:
                path = ""
            }
            throw DraftError(message: path.isEmpty
                ? String(localized: "The reply isn’t valid workout JSON. Paste the whole reply or ask the AI to return only the JSON.")
                : String(localized: "Check the field \(path) in the AI reply."))
        }
        return try validate(reply, mode: mode, profile: profile, allowedLocationIDs: allowedLocationIDs, library: library)
    }

    static func validate(_ reply: Reply, mode: Mode, profile: TrainingProfile,
                         allowedLocationIDs: Set<String>, library: ExerciseLibrary = .bundled) throws -> Self {
        guard reply.version == 1 else {
            throw DraftError(message: String(localized: "This draft version isn’t supported. Generate a new prompt and try again."))
        }
        switch mode {
        case .workout:
            guard reply.workouts.count == 1, reply.plan == nil else {
                throw DraftError(message: String(localized: "Paste one workout with no plan."))
            }
        case .plan:
            guard !reply.workouts.isEmpty, reply.plan != nil else {
                throw DraftError(message: String(localized: "The reply needs a plan and at least one workout."))
            }
        }

        var workoutsByKey: [String: CustomWorkout] = [:]
        let workouts = try reply.workouts.map { definition in
            let name = definition.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !definition.key.isEmpty, workoutsByKey[definition.key] == nil else {
                throw DraftError(message: String(localized: "Every workout needs a name and a unique key."))
            }
            guard allowedLocationIDs.contains(definition.locationID),
                  let location = profile.equipmentLocation(definition.locationID) else {
                throw DraftError(message: String(localized: "\(name) uses a location that wasn’t selected."))
            }
            if let recipe = definition.zoneTwo {
                guard definition.blocks.isEmpty else {
                    throw DraftError(message: String(localized: "Use exercise blocks for mixed strength and Zone 2 cardio."))
                }
                let range = ZoneTwoWorkout.minutesRange
                guard range.contains(recipe.minutes) else {
                    throw DraftError(message: String(localized: "Built-in Zone 2 workouts need \(range.lowerBound)–\(range.upperBound) total minutes. Use a cardio block for shorter sessions."))
                }
                guard ZoneTwo.candidates.contains(recipe.exerciseID), let exercise = library.exercise(id: recipe.exerciseID),
                      allows(exercise, at: location) else {
                    throw DraftError(message: String(localized: "Choose a Zone 2 activity available at \(location.displayName)."))
                }
                guard recipe.rpe.map(PlannedSet.rpeRange.contains) ?? true else {
                    throw DraftError(message: String(localized: "Zone 2 effort must be a number from 1 to 10, or left unset."))
                }
                let plan = ZoneTwo.make(exerciseID: recipe.exerciseID, minutes: recipe.minutes,
                                        library: library, exactDuration: true)
                let items = plan.blocks.compactMap { block -> CustomItem? in
                    guard let set = block.sets.first, case .duration(let seconds) = set.target else { return nil }
                    var item = CustomItem(exerciseID: block.exerciseID, sets: 1, goal: .seconds(seconds),
                                          restSeconds: 0, section: block.section)
                    if block.section == .main {
                        item.targetHeartRateZone = plan.targetZone
                        item.targetRPEBySet = recipe.rpe.map { [0: $0] }
                    }
                    return item
                }
                let workout = CustomWorkout(name: name, items: items, equipmentLocationID: location.id, kind: .zoneTwo)
                workoutsByKey[definition.key] = workout
                return workout
            }
            guard definition.blocks.contains(where: { $0.section == .main }) else {
                throw DraftError(message: String(localized: "\(name) needs a main exercise block."))
            }

            var workout = CustomWorkout(name: name, items: [], equipmentLocationID: location.id)
            var groups: [CustomSuperset] = []
            for block in definition.blocks {
                guard CustomItem.setRange.contains(block.rounds), CustomItem.restRange.contains(block.restSeconds),
                      !block.exercises.isEmpty, block.superset || block.exercises.count == 1 else {
                    throw DraftError(message: String(localized: "\(name) has an invalid exercise block. Check its rounds, rest, and exercises."))
                }
                let items = try block.exercises.map { movement in
                    guard let exercise = library.exercises.first(where: { $0.id == movement.id }) else {
                        throw DraftError(message: String(localized: "\(name) contains an unknown exercise ID, \(movement.id)."))
                    }
                    guard allows(exercise, at: location) else {
                        throw DraftError(message: String(localized: "\(exercise.name) needs equipment that isn’t available at \(location.displayName)."))
                    }
                    let goal: CustomItem.Goal
                    switch (exercise.metric, movement.reps, movement.seconds) {
                    case (.reps, let reps?, nil) where CustomItem.repRange.contains(reps):
                        goal = .reps(reps)
                    case (.duration, nil, let seconds?) where CustomItem.secondsRange.contains(seconds):
                        goal = .seconds(seconds)
                    default:
                        throw DraftError(message: String(localized: "Check the reps or time for \(exercise.name)."))
                    }
                    var item = CustomItem(exerciseID: exercise.id, sets: block.rounds, goal: goal,
                                          restSeconds: block.restSeconds, section: block.section)
                    if let zone = movement.heartRateZone {
                        guard exercise.kind == .cardio, HeartRateRange.zones.contains(zone) else {
                            throw DraftError(message: String(localized: "Check the heart-rate target for \(exercise.name)."))
                        }
                        item.targetHeartRateZone = zone
                    }
                    if let rpe = movement.rpe, exercise.kind == .cardio {
                        guard rpe.count == block.rounds,
                              rpe.allSatisfy({ $0.map(PlannedSet.rpeRange.contains) ?? true }) else {
                            throw DraftError(message: String(localized: "Check the RPE targets for \(exercise.name)."))
                        }
                        item.targetRPEBySet = Dictionary(uniqueKeysWithValues: rpe.enumerated().compactMap { index, value in
                            value.map { (index, $0) }
                        })
                    }
                    return item
                }
                workout.items.append(contentsOf: items)
                if block.superset {
                    groups.append(CustomSuperset(exerciseIDs: items.map(\.id), rounds: block.rounds, restSeconds: block.restSeconds))
                }
            }
            workout.supersets = groups.isEmpty ? nil : groups
            workout.normalize()
            workoutsByKey[definition.key] = workout
            return workout
        }

        guard let definition = reply.plan else { return Self(workouts: workouts, plan: nil) }
        let name = definition.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !definition.weekdays.isEmpty, definition.days.map({ $0 > 0 }) ?? true else {
            throw DraftError(message: String(localized: "Check the plan name, duration, and training days."))
        }
        var plan = CustomTrainingPlan(name: name, duration: definition.days.map(TrainingPlanDuration.days) ?? .ongoing)
        for (day, keys) in definition.weekdays {
            guard let weekday = weekdays.firstIndex(of: day), !keys.isEmpty else {
                throw DraftError(message: String(localized: "The plan has an invalid or empty weekday, \(day)."))
            }
            plan.weekdays[weekday + 1] = try keys.map { key in
                guard let workout = workoutsByKey[key] else {
                    throw DraftError(message: String(localized: "The plan refers to an unknown workout key, \(key)."))
                }
                let main = workout.items(in: .main)
                let isCardio = main.allSatisfy { library.exercise(id: $0.exerciseID)?.kind == .cardio }
                return .init(kind: workout.kind ?? (isCardio ? .cardio : .strengthA), source: .customWorkout(workout.id))
            }
        }
        return Self(workouts: workouts, plan: plan)
    }
}
