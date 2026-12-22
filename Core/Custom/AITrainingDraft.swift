import Foundation

/// A provider-independent exchange format. Parsed data becomes new local objects, with fresh IDs.
struct AITrainingDraft {
    enum Mode {
        case workout
        case plan
    }

    var workouts: [CustomWorkout]
    var plan: CustomTrainingPlan?

    private struct Reply: Decodable {
        let version: Int
        let workouts: [Workout]
        let plan: Plan?
    }

    private struct Workout: Decodable {
        let key: String
        let name: String
        let locationID: String
        let blocks: [Block]
    }

    private struct Block: Decodable {
        let section: WorkoutSection
        let rounds: Int
        let restSeconds: Int
        let superset: Bool
        let exercises: [Movement]
    }

    private struct Movement: Decodable {
        let id: String
        let reps: Int?
        let seconds: Int?
        let rpe: [Int?]?
    }

    private struct Plan: Decodable {
        let name: String
        let days: Int?
        let weekdays: [String: [String]]
    }

    private struct DraftError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

    static func allows(_ exercise: Exercise, at location: EquipmentLocation) -> Bool {
        guard exercise.isAvailable(with: location.equipment) else { return false }
        // Keep equipment-free indoor stand-ins available outside the AI draft flow.
        switch exercise.id {
        case OutdoorCardio.indoorWalk, OutdoorCardio.jogInPlace:
            return location.equipment.contains(.treadmill)
        default:
            return true
        }
    }

    static func prompt(for request: String, mode: Mode, locations: [EquipmentLocation],
                       profile: TrainingProfile, library: ExerciseLibrary = .bundled) -> String {
        let catalogs = locations.map { location in
            (location: location, exercises: library.exercises.filter { allows($0, at: location) })
        }
        let catalog = catalogs.map { location, exercises in
            let movements = exercises.map { exercise in
                let name = OutdoorCardio.outdoorIDs.contains(exercise.id) ? "\(exercise.name) (outdoor)" : exercise.name
                return "\(exercise.id) | \(name) | \(exercise.metric == .reps ? "reps" : "seconds")"
            }
            return "Location ID: \(location.id) (\(location.displayName))\n" + movements.joined(separator: "\n")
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
            ? "Return a plan and the new workouts it uses. Use lowercase weekday names. Each weekday array lists workout keys in rotation order; one workout is scheduled per occurrence of that weekday. Omit rest days. Set days to null for an ongoing plan or a positive number of calendar days for a fixed plan."
            : "Return exactly one workout and set plan to null."
        return """
        Create a draft for Arizona Fit. Reply with one JSON object and no extra text.
        Request: \(request)
        \(scope)
        Preferences: low impact \(profile.lowImpact ? "on" : "off"), low spinal load \(profile.lowSpinalLoad ? "on" : "off").
        Use only the locations listed below. For each workout, use only the exact exercise IDs listed under that workout's location. Use unique workout keys.
        Each list reflects the equipment at that location. Exercises marked outdoor are done outdoors. If a requested exercise is unavailable, pick a suitable exercise from the same location's list.
        Section must be warmUp, main, or coolDown. Include a main block. Each block has 1–10 rounds and 0–600 restSeconds. A standalone block has one exercise; a superset block can contain multiple exercises and rests after each round.
        Use exactly one target per exercise, reps (1–100) or seconds (5–3600), matching the catalog. Optional rpe is an array of one integer from 1–10 or null per round. Omit rpe when unspecified.
        \(example)
        Available exercises by location (ID | name | target):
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
                    if let rpe = movement.rpe {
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
