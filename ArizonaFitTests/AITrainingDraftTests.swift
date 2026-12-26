import Foundation
import XCTest
@testable import ArizonaFit

final class AITrainingDraftTests: XCTestCase {
    private let planReply = """
    {"version":1,"workouts":[
      {"key":"ride","name":"Bike intervals","locationID":"gym","blocks":[
        {"section":"main","rounds":3,"restSeconds":30,"superset":true,
         "exercises":[{"id":"air-bike","seconds":60,"rpe":[6,8,10]},{"id":"push-up","reps":5}]}]},
      {"key":"push","name":"Push","locationID":"home","blocks":[
        {"section":"main","rounds":2,"restSeconds":60,"superset":false,"exercises":[{"id":"push-up","reps":10}]}]}
    ],"plan":{"name":"Rotation","days":28,"weekdays":{"monday":["ride","push"]}}}
    """

    private var profile: TrainingProfile {
        var profile = TrainingProfile()
        profile.setEquipment([.airBike], at: "gym")
        return profile
    }

    func testSiriResolvesOnlyNamedLocationsAndDefaultsWhenNoneWereNamed() throws {
        var profile = profile
        profile.setDefaultEquipmentLocation("gym")
        XCTAssertEqual(SiriTrainingLocations.resolve([], profile: profile)?.map(\.id), ["gym"])
        XCTAssertEqual(SiriTrainingLocations.resolve(["Home", "gym", " Gym "], profile: profile)?.map(\.id),
                       ["home", "gym"])
        XCTAssertNil(SiriTrainingLocations.resolve(["home", "office"], profile: profile))

        let otherGym = try XCTUnwrap(profile.addEquipmentLocation(named: "Gym"))
        XCTAssertNil(SiriTrainingLocations.resolve(["Gym"], profile: profile))
        XCTAssertEqual(SiriTrainingLocations.resolve([otherGym], profile: profile)?.map(\.id), [otherGym])
    }

    func testSiriDraftChecksRequestedTimeAndSchedule() throws {
        let draft = try AITrainingDraft.parse(planReply, mode: .plan, profile: profile,
                                              allowedLocationIDs: ["home", "gym"])
        let generation = UUID()
        let request = SiriTrainingDraftRequest(instructions: "Plan strength training", locationIDs: ["home", "gym"],
                                      weeks: 4, trainingDaysPerWeek: 1, minutesPerWorkout: 20,
                                      profileGeneration: generation)
        XCTAssertTrue(request.accepts(draft))
        XCTAssertTrue(request.prompt.contains("28 calendar days"))

        let tooShort = SiriTrainingDraftRequest(instructions: "", locationIDs: ["home", "gym"],
                                       weeks: 4, trainingDaysPerWeek: 1, minutesPerWorkout: 1,
                                       profileGeneration: generation)
        XCTAssertFalse(tooShort.accepts(draft))
        let wrongDays = SiriTrainingDraftRequest(instructions: "", locationIDs: ["home", "gym"],
                                        weeks: 4, trainingDaysPerWeek: 2, minutesPerWorkout: 20,
                                        profileGeneration: generation)
        XCTAssertFalse(wrongDays.accepts(draft))
    }

    func testSiriSingleWorkoutRequiresSelectedLocationAndRequestedZone() throws {
        let request = SiriTrainingDraftRequest(instructions: "Draft a Zone 2 workout", locationIDs: ["gym"],
                                               weeks: nil, trainingDaysPerWeek: nil, minutesPerWorkout: 25,
                                               profileGeneration: UUID(), mode: .workout, requiresZoneTwo: true)
        let reply = """
        {"version":1,"workouts":[{"key":"ride","name":"Steady ride","locationID":"gym","blocks":[],
          "zoneTwo":{"exerciseID":"air-bike","minutes":25}}]}
        """
        let draft = try AITrainingDraft.parse(reply, mode: .workout, profile: profile, allowedLocationIDs: ["gym"])
        XCTAssertTrue(request.accepts(draft))

        let workout = try XCTUnwrap(draft.workouts.first)
        var changed = workout
        changed.equipmentLocationID = "home"
        XCTAssertFalse(request.accepts(.init(workouts: [changed], plan: nil)))
        changed = workout
        changed.items = changed.items.map { item in
            var item = item
            item.targetHeartRateZone = nil
            return item
        }
        XCTAssertFalse(request.accepts(.init(workouts: [changed], plan: nil)))
        XCTAssertFalse(request.accepts(.init(workouts: [workout, workout], plan: nil)))
    }

    func testSiriMixedWorkoutCanIncludeZoneTwoWithinShortTimeLimit() throws {
        let request = SiriTrainingDraftRequest(instructions: "Short strength and Zone 2 cardio", locationIDs: ["gym"],
                                               weeks: nil, trainingDaysPerWeek: nil, minutesPerWorkout: 10,
                                               profileGeneration: UUID(), mode: .workout,
                                               requiresZoneTwo: true, requiresStrength: true)
        let reply = """
        {"version":1,"workouts":[{"key":"mix","name":"Push and ride","locationID":"gym","blocks":[
          {"section":"main","rounds":1,"restSeconds":30,"superset":false,
           "exercises":[{"id":"push-up","reps":8}]},
          {"section":"main","rounds":1,"restSeconds":0,"superset":false,
           "exercises":[{"id":"air-bike","seconds":480,"heartRateZone":2}]}]}]}
        """
        let draft = try AITrainingDraft.parse(reply, mode: .workout, profile: profile, allowedLocationIDs: ["gym"])
        XCTAssertTrue(request.accepts(draft))

        var cardioOnly = try XCTUnwrap(draft.workouts.first)
        cardioOnly.items.removeAll { $0.exerciseID == "push-up" }
        XCTAssertFalse(request.accepts(.init(workouts: [cardioOnly], plan: nil)))
    }

    func testSiriContextIncludesSelectedInventoryAndTrainingSettings() throws {
        var profile = profile
        profile.setDefaultEquipmentLocation("gym")
        profile.setEquipment([.rogueEchoBike], at: "gym")
        profile.lowImpact = true
        profile.planMinutes = 25
        profile.goal = .endurance
        let summary = SiriTrainingLocations.draftingContext(profile)
        XCTAssertTrue(summary.contains("Selected equipment location: \(profile.defaultEquipmentLocation.displayName)"))
        XCTAssertTrue(summary.contains("Eligible Zone 2 activities:"))
        let gymSummary = try XCTUnwrap(summary.split(separator: "\n").first { $0.hasPrefix("Gym:") })
        let eligibleActivities = try XCTUnwrap(gymSummary.components(separatedBy: "Eligible Zone 2 activities:").last)
        XCTAssertTrue(eligibleActivities.contains(RogueEchoMachine.bike.exerciseName))
        XCTAssertTrue(summary.contains("Preferred workout length: 25 minutes"))
        XCTAssertTrue(summary.contains("Low impact only: on"))
        XCTAssertTrue(summary.contains(profile.goal.title))
        let exercises = AITrainingDraft.eligibleExercises(at: profile.defaultEquipmentLocation, profile: profile)
        XCTAssertTrue(exercises.contains { $0.id == RogueEchoMachine.bike.exerciseID })
        XCTAssertFalse(exercises.contains { $0.id == ExerciseLibrary.ID.easyRun })
    }

    func testFencedPlanImportsRotationLocationAndSupersetTargets() throws {
        let draft = try AITrainingDraft.parse("```json\r\n\(planReply)\r\n```", mode: .plan, profile: profile,
                                              allowedLocationIDs: ["home", "gym"])
        let bike = try XCTUnwrap(draft.workouts.first)
        let plan = try XCTUnwrap(draft.plan)
        XCTAssertEqual(bike.equipmentLocationID, "gym")
        XCTAssertEqual(bike.supersets?.first?.rounds, 3)
        XCTAssertEqual(bike.plan.blocks.first?.sets.map(\.targetRPE), [6, 8, 10])
        XCTAssertEqual(plan.duration, .days(28))
        XCTAssertEqual(plan.weekdays[2]?.compactMap { $0.savedWorkout(in: draft.workouts)?.name }, ["Bike intervals", "Push"])
    }

    func testZoneTwoRecipeKeepsTheWorkoutTimeAndRotatesWithAnotherWorkout() throws {
        let reply = """
        {"version":1,"workouts":[
          {"key":"ride","name":"Steady ride","locationID":"gym","blocks":[],
           "zoneTwo":{"exerciseID":"air-bike","minutes":25,"rpe":4}},
          {"key":"intervals","name":"Bike intervals","locationID":"gym","blocks":[
            {"section":"main","rounds":2,"restSeconds":60,"superset":false,
             "exercises":[{"id":"air-bike","seconds":30,"rpe":[6,7]}]}]}
        ],"plan":{"name":"Cardio rotation","days":28,"weekdays":{"monday":["ride","intervals"]}}}
        """
        let draft = try AITrainingDraft.parse(reply, mode: .plan, profile: profile, allowedLocationIDs: ["gym"])
        let ride = try XCTUnwrap(draft.workouts.first)
        XCTAssertEqual(ride.kind, .zoneTwo)
        XCTAssertEqual(ride.plan.blocks.map(\.section), [.warmUp, .main, .coolDown])
        XCTAssertEqual(ride.items.map(\.targetHeartRateZone), [nil, 2, nil])
        XCTAssertEqual(ride.plan.blocks[1].sets.first?.targetRPE, 4)
        XCTAssertEqual(WorkoutEstimate.seconds(for: ride.plan), 25 * 60)
        XCTAssertEqual(draft.plan?.weekdays[2]?.compactMap { $0.savedWorkout(in: draft.workouts)?.name },
                       ["Steady ride", "Bike intervals"])
        XCTAssertEqual(draft.workouts.last?.plan.blocks.first?.sets.map(\.targetRPE), [6, 7])
        XCTAssertThrowsError(try AITrainingDraft.parse(reply, mode: .plan, profile: TrainingProfile(),
                                                       allowedLocationIDs: ["gym"]))
    }

    func testStructuredPlanValidationRejectsAnExerciseAtTheWrongLocation() throws {
        let reply = try JSONDecoder().decode(AITrainingDraft.Reply.self, from: Data(planReply.utf8))
        let structured = try AITrainingDraft.validate(reply, mode: .plan, profile: profile,
                                                      allowedLocationIDs: ["home", "gym"])
        XCTAssertEqual(structured.workouts.compactMap(\.equipmentLocationID), ["gym", "home"])
        XCTAssertEqual(structured.plan?.trainingDays, [2])

        var changed = profile
        changed.setEquipment([.airBike], at: "home")
        changed.setEquipment([], at: "gym")
        XCTAssertThrowsError(try AITrainingDraft.validate(reply, mode: .plan, profile: changed,
                                                           allowedLocationIDs: ["home", "gym"]))
    }

    func testInvalidDraftRejectsUnavailableEquipmentAndUnknownWorkoutKey() {
        XCTAssertThrowsError(try AITrainingDraft.parse(planReply, mode: .plan, profile: TrainingProfile(),
                                                       allowedLocationIDs: ["home", "gym"]))
        let badKey = planReply.replacingOccurrences(of: #"["ride","push"]"#, with: #"["ride","missing"]"#)
        XCTAssertThrowsError(try AITrainingDraft.parse(badKey, mode: .plan, profile: profile,
                                                       allowedLocationIDs: ["home", "gym"]))
        XCTAssertThrowsError(try AITrainingDraft.parse(planReply, mode: .workout, profile: profile,
                                                       allowedLocationIDs: ["home", "gym"]))
    }

    func testPromptListsOnlyExercisesAvailableAtEachLocation() throws {
        var profile = profile
        profile.setEquipment([.airBike, .treadmill], at: "gym")
        let locations = try ["home", "gym"].map { try XCTUnwrap(profile.equipmentLocation($0)) }
        let prompt = AITrainingDraft.prompt(for: "Walk indoors", mode: .plan, locations: locations, profile: profile)
        let sections = prompt.components(separatedBy: "Location ID: ")
        XCTAssertEqual(sections.count, 3)
        XCTAssertTrue(prompt.contains("use only the exact exercise IDs listed under that workout's location"))
        let home = try XCTUnwrap(sections.first { $0.hasPrefix("home ") })
        let gym = try XCTUnwrap(sections.first { $0.hasPrefix("gym ") })
        for id in [OutdoorCardio.treadmillWalk, OutdoorCardio.treadmillRun, OutdoorCardio.indoorWalk,
                   OutdoorCardio.jogInPlace, "air-bike"] {
            XCTAssertFalse(home.contains("\n\(id) | "), id)
            XCTAssertTrue(gym.contains("\n\(id) | "), id)
        }
        XCTAssertTrue(home.contains("\nbrisk-walk | Walk (outdoor) | seconds"))
    }

    func testDraftRequiresTreadmillAtItsOwnLocationAndRejectsLegacyExerciseIDs() {
        var equipped = profile
        equipped.setEquipment([.treadmill], at: "home")
        for id in [OutdoorCardio.treadmillWalk, OutdoorCardio.treadmillRun,
                   OutdoorCardio.indoorWalk, OutdoorCardio.jogInPlace] {
            let reply = planReply.replacingOccurrences(of: #""air-bike""#, with: "\"\(id)\"")
            XCTAssertThrowsError(try AITrainingDraft.parse(reply, mode: .plan, profile: equipped,
                                                           allowedLocationIDs: ["home", "gym"]), id)
            var gymEquipped = equipped
            gymEquipped.setEquipment([.airBike, .treadmill], at: "gym")
            XCTAssertNoThrow(try AITrainingDraft.parse(reply, mode: .plan, profile: gymEquipped,
                                                       allowedLocationIDs: ["home", "gym"]), id)
        }
        equipped.setEquipment([.airBike, .treadmill], at: "gym")
        let legacy = planReply.replacingOccurrences(of: #""air-bike""#, with: "\"\(OutdoorCardio.treadmill)\"")
        XCTAssertThrowsError(try AITrainingDraft.parse(legacy, mode: .plan, profile: equipped,
                                                       allowedLocationIDs: ["home", "gym"]))
    }

    @MainActor
    func testApprovalRechecksLocationEquipmentAfterReview() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = TrainingStore(file: .init(url: directory.appendingPathComponent("training.json")), savedPlansOnly: true)
        XCTAssertTrue(store.updateProfile { $0.setEquipment([.treadmill], at: "gym") })
        let reply = planReply.replacingOccurrences(of: #""air-bike""#, with: "\"\(OutdoorCardio.indoorWalk)\"")
        let draft = try AITrainingDraft.parse(reply, mode: .plan, profile: store.profile,
                                              allowedLocationIDs: ["home", "gym"])
        XCTAssertTrue(store.updateProfile { $0.setEquipment([], at: "gym") })
        XCTAssertFalse(store.saveAIDraft(draft, for: store.generation))
        XCTAssertTrue(store.data.customWorkouts.isEmpty)
        XCTAssertTrue(store.data.customTrainingPlans.isEmpty)
    }

    @MainActor
    func testApprovalSavesWorkoutsAndInactivePlanTogether() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = TrainingStore(file: .init(url: directory.appendingPathComponent("training.json")), savedPlansOnly: true)
        XCTAssertTrue(store.updateProfile { $0 = profile })
        let draft = try AITrainingDraft.parse(planReply, mode: .plan, profile: store.profile,
                                              allowedLocationIDs: ["home", "gym"])

        XCTAssertFalse(store.saveAIDraft(draft, for: UUID()))
        XCTAssertTrue(store.data.customWorkouts.isEmpty)
        XCTAssertTrue(store.data.customTrainingPlans.isEmpty)
        XCTAssertTrue(store.saveAIDraft(draft, for: store.generation))
        XCTAssertFalse(store.saveAIDraft(draft, for: store.generation))
        store.retryLoad()

        XCTAssertEqual(store.data.customWorkouts.count, 2)
        let plan = try XCTUnwrap(store.data.customTrainingPlans.first)
        XCTAssertFalse(store.data.isPlanRunning(plan))
        XCTAssertEqual(plan.weekdays[2]?.compactMap { $0.savedWorkout(in: store.data.customWorkouts)?.name }, ["Bike intervals", "Push"])
    }
}
