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
