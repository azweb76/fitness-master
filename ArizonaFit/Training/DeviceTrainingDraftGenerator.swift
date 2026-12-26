import Foundation
import FoundationModels

@available(iOS 27.3, *)
@Generable
private struct GeneratedTrainingWeek {
    @Guide(description: "A short name for this training plan.")
    var title: String
    @Guide(description: "Calendar days, or zero for an ongoing plan.", .range(0...366))
    var durationDays: Int
    @Guide(description: "One entry per distinct training weekday. Omit rest days.", .count(1...7))
    var days: [GeneratedTrainingDay]
}

@available(iOS 27.3, *)
@Generable
private struct GeneratedTrainingDay {
    @Guide(description: "Sunday is 1, Monday is 2, through Saturday at 7.", .range(1...7))
    var weekday: Int
    @Guide(description: "The number of the requested equipment location.")
    var locationNumber: Int
    @Guide(description: "Short workout focus, such as upper body, full body, or easy cardio.")
    var focus: String
    @Guide(description: "A distinct second workout focus or variation for this weekday. Keep its training goal and location. Omit for a one-week plan, an explicitly repeated workout, or when no suitable alternative exists.")
    var alternateFocus: String?
}

@available(iOS 27.3, *)
@Generable
private struct GeneratedTrainingWorkout {
    @Guide(description: "Short descriptive name.")
    var title: String
    @Guide(description: "Exercise blocks in order, including a main block. An empty list if using the built-in Zone 2 workout.", .count(0...8))
    var blocks: [GeneratedTrainingBlock]
    @Guide(description: "The built-in Zone 2 workout for steady, easy aerobic work. Omit when using exercise blocks.")
    var zoneTwo: GeneratedZoneTwoWorkout?
}

@available(iOS 27.3, *)
@Generable
private struct GeneratedZoneTwoWorkout {
    @Guide(description: "Exercise number from the approved list marked Zone 2 eligible.")
    var exerciseNumber: Int
    @Guide(description: "Total workout minutes, including warm-up and cool-down.", .range(AITrainingDraft.ZoneTwoWorkout.minutesRange))
    var minutes: Int
    @Guide(description: "Optional RPE from 1 to 10 for the steady portion.", .range(PlannedSet.rpeRange))
    var rpe: Int?
}

@available(iOS 27.3, *)
@Generable
private struct GeneratedTrainingBlock {
    @Guide(description: "Write warmUp, main, or coolDown.", .anyOf(["warmUp", "main", "coolDown"]))
    var section: String
    @Guide(description: "Number of sets, or number of rounds for a superset.", .range(1...10))
    var rounds: Int
    @Guide(description: "Rest after a set or superset round, in seconds.", .range(0...600))
    var restSeconds: Int
    @Guide(description: "One exercise for a regular block, or several for a superset.", .count(1...4))
    var movements: [GeneratedTrainingMovement]
}

@available(iOS 27.3, *)
@Generable
private struct GeneratedTrainingMovement {
    @Guide(description: "Exercise number from the approved list.")
    var number: Int
    @Guide(description: "Number of reps for a reps exercise, or seconds for a timed exercise.")
    var amount: Int
    @Guide(description: "A heart-rate zone, from 1 to 5, for a cardio exercise only. Omit otherwise.")
    var heartRateZone: Int?
    @Guide(description: "For cardio exercises only, optional RPE targets from 1 to 10. Give one value for all rounds, or one per round when they differ.")
    var rpe: [Int]?
}

@available(iOS 27.3, *)
struct DeviceTrainingDraftGenerator {
    private let model = SystemLanguageModel.default
    private let library = ExerciseLibrary.bundled
    private let instructions = "Create a fitness draft for Arizona Fit. Follow the requested training goals and only use the listed locations and exercises."

    func generate(request: SiriTrainingDraftRequest, profile: TrainingProfile,
                  locations: [EquipmentLocation]) async throws -> AITrainingDraft {
        if request.mode == .workout {
            guard locations.count == 1, let location = locations.first else {
                throw invalidDraft("Select one equipment location for the workout.")
            }
            let workout = try await workout(session: "workout", focus: request.instructions, key: "workout",
                                            request: request, profile: profile, location: location)
            let reply = AITrainingDraft.Reply(version: 1, workouts: [workout], plan: nil)
            return try AITrainingDraft.validate(reply, mode: .workout, profile: profile,
                                                allowedLocationIDs: request.locationIDs)
        }

        let locationNames = locations.enumerated().map { index, location in
            "\(index + 1): \(location.displayName) — \(AITrainingDraft.equipmentDescription(location.equipment))"
        }.joined(separator: "\n")
        let weekPrompt = """
        Plan one repeating week for this request. Follow the exact weekdays and location assignments if specified. Choose workout focuses that fit the saved equipment. Choose a compatible alternative if necessary and keep the requested training days.
        \(AITrainingDraft.rotationGuidance)
        Describe the second option in alternateFocus when applicable.
        Saved equipment locations:
        \(locationNames)
        Saved training preferences (use when the request leaves a choice open):
        \(SiriTrainingLocations.settingsSummary(profile))

        \(request.prompt)
        """
        var week = try await respond(weekPrompt, as: GeneratedTrainingWeek.self)
        if !valid(week, request: request, locationCount: locations.count) {
            week = try await respond(weekPrompt + "\nChoose distinct weekdays, use only the listed location numbers, and match the requested count.", as: GeneratedTrainingWeek.self)
        }
        guard valid(week, request: request, locationCount: locations.count) else {
            throw invalidDraft("The draft couldn’t match the requested training days or locations.")
        }

        let days = request.weeks.map { $0 * 7 } ?? (week.durationDays > 0 ? week.durationDays : nil)
        var workouts: [AITrainingDraft.Workout] = []
        var schedule: [String: [String]] = [:]
        for day in week.days.sorted(by: { $0.weekday < $1.weekday }) {
            try Task.checkCancellation()
            let location = locations[day.locationNumber - 1]
            let workout = try await workout(for: day, request: request, profile: profile, location: location)
            workouts.append(workout)
            var rotation = [workout.key]
            if days.map({ $0 > 7 }) ?? true,
               let focus = day.alternateFocus?.trimmingCharacters(in: .whitespacesAndNewlines),
               !focus.isEmpty {
                do {
                    let alternate = try await self.workout(for: day, request: request, profile: profile, location: location,
                                                           alternate: (focus, workout))
                    if alternate.blocks != workout.blocks || alternate.zoneTwo != workout.zoneTwo {
                        workouts.append(alternate)
                        rotation.append(alternate.key)
                    }
                } catch {
                    try Task.checkCancellation()
                    // Keep the primary session if a distinct alternate does not fit.
                }
            }
            schedule[AITrainingDraft.weekdays[day.weekday - 1]] = rotation
        }

        let reply = AITrainingDraft.Reply(version: 1, workouts: workouts,
            plan: .init(name: week.title, days: days, weekdays: schedule))
        let draft = try AITrainingDraft.validate(reply, mode: .plan, profile: profile,
                                                allowedLocationIDs: request.locationIDs)
        guard request.accepts(draft) else {
            throw invalidDraft("The draft doesn’t fit the requested plan length, training days, or workout time.")
        }
        return draft
    }

    private func valid(_ week: GeneratedTrainingWeek, request: SiriTrainingDraftRequest, locationCount: Int) -> Bool {
        guard locationCount > 0 else { return false }
        let days = Set(week.days.map(\.weekday))
        return !week.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !days.isEmpty && days.count == week.days.count &&
            (request.trainingDaysPerWeek.map { $0 == days.count } ?? true) &&
            week.days.allSatisfy { (1...7).contains($0.weekday) && (1...locationCount).contains($0.locationNumber) }
    }

    private func workout(for day: GeneratedTrainingDay, request: SiriTrainingDraftRequest, profile: TrainingProfile,
                         location: EquipmentLocation, alternate: (focus: String, primary: AITrainingDraft.Workout)? = nil)
        async throws -> AITrainingDraft.Workout {
        let weekday = AITrainingDraft.weekdays[day.weekday - 1]
        let key = "day-\(day.weekday)" + (alternate == nil ? "" : "-alternate")
        return try await workout(session: "\(weekday) workout", focus: alternate?.focus ?? day.focus, key: key,
                                 request: request, profile: profile, location: location, alternate: alternate?.primary)
    }

    private func workout(session: String, focus: String, key: String, request: SiriTrainingDraftRequest,
                         profile: TrainingProfile, location: EquipmentLocation,
                         alternate: AITrainingDraft.Workout? = nil) async throws -> AITrainingDraft.Workout {
        let allowed = AITrainingDraft.eligibleExercises(at: location, profile: profile, library: library)
        guard !allowed.isEmpty else { throw invalidDraft("No exercises match the equipment and movement preferences at a selected location.") }
        let useBlocks = request.requiresStrength || request.minutesPerWorkout.map {
            $0 < AITrainingDraft.ZoneTwoWorkout.minutesRange.lowerBound
        } == true
        let format = useBlocks
            ? "Use exercise blocks and omit zoneTwo. Set heartRateZone to 2 for requested steady Zone 2 cardio in the main section."
            : "For steady cardio-only Zone 2, fill in zoneTwo and leave blocks empty. If strength is also requested, use blocks, omit zoneTwo, and set heartRateZone to 2 for the steady cardio block."
        let variation = alternate.map {
            let movements = $0.mainExerciseIDs.sorted().compactMap { library.exercise(id: $0)?.name }
            return "Build an alternate workout with the same goal and a distinct title. Vary the cardio format or change at least one of these main exercises: \(movements.joined(separator: ", "))."
        } ?? ""
        let prompt = """
        Build only the \(session) for \(location.displayName).
        Focus: \(focus)
        \(variation)
        Available equipment: \(AITrainingDraft.equipmentDescription(location.equipment)).
        Saved training preferences (use when the request leaves a choice open):
        \(SiriTrainingLocations.settingsSummary(profile))
        Use only exercise numbers in the list below. If a requested exercise is unavailable, choose an eligible alternative for the same training purpose. Match reps or seconds. Include enough rest to fit the time limit.
        \(AITrainingDraft.cardioGuidance)
        \(format)
        \(AITrainingDraft.supersetGuidance)
        \(request.prompt)
        """
        let (exercises, catalogPrompt) = try await fittingCatalog(allowed, prompt: prompt, focus: focus)
        let initial = try await respond(catalogPrompt, as: GeneratedTrainingWorkout.self)
        do {
            return try validatedWorkout(initial, key: key, exercises: exercises, location: location,
                                        profile: profile, request: request)
        } catch let error as AITrainingDraft.DraftError {
            let retry = catalogPrompt + "\nCorrect this validation issue: \(error.message) Keep the workout within the requested time and use only the approved exercise numbers."
            let corrected = try await respond(retry, as: GeneratedTrainingWorkout.self)
            return try validatedWorkout(corrected, key: key, exercises: exercises, location: location,
                                        profile: profile, request: request)
        }
    }

    private func fittingCatalog(_ exercises: [Exercise], prompt: String, focus: String) async throws -> ([Exercise], String) {
        let preferred = Set(ExerciseMatcher.matches(focus, in: library).map(\.id))
        let remaining = exercises.filter { !preferred.contains($0.id) }
        let ranked = exercises.filter { preferred.contains($0.id) }
            + remaining.filter { ZoneTwo.candidates.contains($0.id) }
            + remaining.filter { !ZoneTwo.candidates.contains($0.id) }
        let schemaTokens = try await model.tokenCount(for: GeneratedTrainingWorkout.generationSchema)
        let instructionTokens = try await model.tokenCount(for: Instructions(instructions))
        var count = ranked.count
        while count > 0 {
            let candidate = Array(ranked.prefix(count))
            let lines = candidate.enumerated().map { offset, exercise in
                let outdoors = OutdoorCardio.outdoorIDs.contains(exercise.id) ? ", outdoor" : ""
                return "\(offset + 1): \(exercise.name) (\(exercise.kind.rawValue), \(exercise.metric == .reps ? "reps" : "seconds")\(outdoors)); \(AITrainingDraft.exerciseContext(exercise))"
            }
            let text = prompt + "\nApproved exercises:\n" + lines.joined(separator: "\n")
            let promptTokens = try await model.tokenCount(for: Prompt(text))
            if promptTokens + schemaTokens + instructionTokens + 1_200 <= model.contextSize { return (candidate, text) }
            count /= 2
        }
        throw invalidDraft("The workout request is too long for the on-device model. Try a shorter request.")
    }

    private func validatedWorkout(_ generated: GeneratedTrainingWorkout, key: String,
                                  exercises: [Exercise], location: EquipmentLocation,
                                  profile: TrainingProfile, request: SiriTrainingDraftRequest) throws -> AITrainingDraft.Workout {
        let blocks = try generated.blocks.map { block -> AITrainingDraft.Block in
            guard let section = WorkoutSection(rawValue: block.section), CustomItem.setRange.contains(block.rounds) else {
                throw invalidDraft("A workout is missing a valid exercise section.")
            }
            let movements = try block.movements.map { movement -> AITrainingDraft.Movement in
                guard (1...exercises.count).contains(movement.number) else {
                    throw invalidDraft("A workout included an exercise outside the approved list.")
                }
                let exercise = exercises[movement.number - 1]
                let rpe = movement.rpe.map { targets in
                    (targets.count == 1 ? Array(repeating: targets[0], count: block.rounds) : targets).map(Optional.some)
                }
                return .init(id: exercise.id, reps: exercise.metric == .reps ? movement.amount : nil,
                             seconds: exercise.metric == .duration ? movement.amount : nil, rpe: rpe,
                             heartRateZone: movement.heartRateZone)
            }
            return .init(section: section, rounds: block.rounds, restSeconds: block.restSeconds,
                         superset: movements.count > 1, exercises: movements)
        }
        let zoneTwo = try generated.zoneTwo.map { recipe in
            guard (1...exercises.count).contains(recipe.exerciseNumber) else {
                throw invalidDraft("A workout included an exercise outside the approved list.")
            }
            return AITrainingDraft.ZoneTwoWorkout(exerciseID: exercises[recipe.exerciseNumber - 1].id,
                                                minutes: recipe.minutes, rpe: recipe.rpe)
        }
        let workout = AITrainingDraft.Workout(key: key, name: generated.title,
                                               locationID: location.id, blocks: blocks, zoneTwo: zoneTwo)
        let reply = AITrainingDraft.Reply(version: 1, workouts: [workout], plan: nil)
        let draft = try AITrainingDraft.validate(reply, mode: .workout, profile: profile,
                                                allowedLocationIDs: [location.id])
        if let minutes = request.minutesPerWorkout, let plan = draft.workouts.first?.plan,
           WorkoutEstimate.seconds(for: plan) > Double(minutes) * 60 {
            throw invalidDraft("A workout exceeded the requested time, including rests.")
        }
        if request.mode == .workout, !request.accepts(draft) {
            throw invalidDraft("Include each requested activity in the main workout. For a mixed session, use separate strength and steady Zone 2 cardio blocks.")
        }
        return workout
    }

    private func respond<T: Generable>(_ prompt: String, as type: T.Type) async throws -> T {
        let session = LanguageModelSession(model: model, instructions: instructions)
        return try await session.respond(to: prompt, generating: type,
                                         options: GenerationOptions(temperature: 0.2, maximumResponseTokens: 900)).content
    }

    private func invalidDraft(_ message: LocalizedStringResource) -> AITrainingDraft.DraftError {
        .init(message: String(localized: message))
    }
}
