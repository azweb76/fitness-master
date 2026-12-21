import XCTest
@testable import ArizonaFit

final class WorkoutDiscoveryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testCustomWorkoutFlagsReflectPreparedMovements() {
        var data = TrainingData()
        data.profile.equipment = [.barbell]
        func custom(_ name: String, _ id: String) -> CustomWorkout {
            CustomWorkout(name: name, items: [
                CustomItem(exerciseID: id, sets: 2, goal: .reps(8), restSeconds: 30)
            ])
        }
        let jumping = custom("Jump training", "jump-squat")
        let lifting = custom("Deadlift training", "barbell-deadlift")
        let bridge = custom("Bridge training", "glute-bridge")
        data.customWorkouts = [jumping, lifting, bridge]
        data.profile.lowImpact = true
        var catalog = WorkoutCatalog(data: data, classMinutes: 30, now: now)
        let lowImpact = catalog.results(query: jumping.name, filter: .init(hidesMovementFlags: true)).first
        XCTAssertEqual(lowImpact?.movementFlags, [])
        XCTAssertEqual(lowImpact?.preparedPlan.blocks.map(\.exerciseID), ["squat-calf-raise"])
        XCTAssertEqual(catalog.entries.first { $0.id == .custom(lifting.id) }?.movementFlags, [])

        data.profile.lowImpact = false
        data.profile.lowSpinalLoad = true
        catalog = WorkoutCatalog(data: data, classMinutes: 30, now: now)
        let lowSpinalLoad = catalog.results(query: lifting.name, filter: .init(hidesMovementFlags: true)).first
        XCTAssertEqual(lowSpinalLoad?.movementFlags, [])
        XCTAssertEqual(lowSpinalLoad?.preparedPlan.blocks.map(\.exerciseID), ["glute-bridge"])
        XCTAssertEqual(catalog.entries.first { $0.id == .custom(jumping.id) }?.movementFlags, [])

        data.profile.lowImpact = true
        catalog = WorkoutCatalog(data: data, classMinutes: 30, now: now)
        XCTAssertTrue(catalog.entries.contains { $0.id == .custom(bridge.id) })
        XCTAssertEqual(catalog.entries.first { $0.id == .hiit(.power) }?.movementFlags, [.highImpact, .spinalLoad])
        let matches = catalog.results(query: "", filter: .init(category: .custom))
        XCTAssertEqual(matches.first?.id, .custom(bridge.id))
        XCTAssertEqual(matches.count, 3)
        let byName = catalog.results(query: "", filter: .init(category: .custom, sortOrder: .name))
        XCTAssertEqual(byName.map(\.title), [bridge.name, lifting.name, jumping.name])
        let byDuration = catalog.results(query: "", filter: .init(sortOrder: .shortest))
        let durations = byDuration.map(\.requirements.seconds)
        XCTAssertEqual(durations, durations.sorted())
        let watch = WatchContext.make(from: data, now: now)
        XCTAssertEqual(watch.quick.first { $0.workoutSource == .custom(jumping.id) }?.movementFlags, .highImpact)
        XCTAssertEqual(watch.quick.first { $0.workoutSource == .custom(lifting.id) }?.movementFlags, .spinalLoad)
    }

    func testStableIdentitySurvivesNewEquipmentAndClassRegeneration() throws {
        let a = WorkoutCatalog(data: TrainingData(), classMinutes: 30, now: now)
        var equipped = TrainingData()
        equipped.profile.equipment = [.dumbbells, .treadmill]
        let b = WorkoutCatalog(data: equipped, classMinutes: 60, now: now + 86_400)
        let stableIDs: [WorkoutCatalogID] = [.builtIn(.fullBody), .interval(.strengthEMOM), .interval(.powerEMOM), .hiit(.power)]
        for id in stableIDs {
            let first = try XCTUnwrap(a.entries.first { $0.id == id })
            let second = try XCTUnwrap(b.entries.first { $0.id == id })
            XCTAssertEqual(first.id, second.id)
            XCTAssertNotEqual(first.plan.id, second.plan.id)
        }
        XCTAssertEqual(Set(a.entries.map(\.id)).count, a.entries.count)
        XCTAssertEqual(a.entries.filter { $0.category == .interval }.count, 4)
    }

    func testSearchAndEquipmentFiltersUseAvailablePrescription() throws {
        var data = TrainingData()
        data.profile.equipment = []
        let custom = CustomWorkout(name: "Garage strength", items: [
            CustomItem(exerciseID: "goblet-squat", sets: 2, goal: .reps(8), restSeconds: 30)
        ])
        data.customWorkouts = [custom]
        var catalog = WorkoutCatalog(data: data, classMinutes: 45, now: now)
        XCTAssertTrue(catalog.results(query: "Garage strength").isEmpty)
        XCTAssertTrue(catalog.entries.contains { $0.id == .custom(custom.id) }, "An existing favorite must remain removable")

        data.profile.equipment = [.dumbbells]
        catalog = WorkoutCatalog(data: data, classMinutes: 45, now: now)
        let results = catalog.results(query: "goblet squat",
                                      filter: WorkoutCatalogFilter(duration: 5, gear: .requires(.dumbbells),
                                                                   category: .custom, environment: .indoors, lowImpact: true))
        XCTAssertEqual(results.map(\.id), [.custom(custom.id)])
        XCTAssertTrue(catalog.results(query: "Garage strength", filter: WorkoutCatalogFilter(gear: .bodyweight)).isEmpty)
        XCTAssertTrue(catalog.results(query: "Garage strength", filter: WorkoutCatalogFilter(environment: .outdoors)).isEmpty)
        XCTAssertTrue(catalog.results(query: "walk", filter: WorkoutCatalogFilter(environment: .outdoors))
            .contains { $0.id == .builtIn(.shortWalk) })
        let muscle = try XCTUnwrap(results.first?.requirements.muscles.first)
        XCTAssertEqual(catalog.results(query: "goblet squat", filter: WorkoutCatalogFilter(muscle: muscle, category: .custom))
            .map(\.id), [.custom(custom.id)])
    }

    func testSurpriseUsesTimeEquipmentSorenessAndLowImpactTogether() {
        var data = TrainingData()
        data.profile.equipment = []
        data.profile.soreSpots = [.knee]
        data.profile.lowImpact = true
        let catalog = WorkoutCatalog(data: data, classMinutes: 30, now: now)
        let options = catalog.surpriseCandidates(within: 15, lowImpactOnly: true)
        XCTAssertFalse(options.isEmpty)
        XCTAssertTrue(options.allSatisfy {
            $0.requirements.seconds <= 900 && $0.requirements.equipment.isEmpty &&
                $0.requirements.isLowImpact && $0.requirements.avoidsSoreSpots
        })
        XCTAssertTrue(catalog.surpriseCandidates(within: 1, lowImpactOnly: true).isEmpty)
        XCTAssertTrue(catalog.surpriseCandidates(within: 30, lowImpactOnly: true, query: "not a workout").isEmpty)
    }

    func testFavoriteSyncMergesIndependentChangesAndDoesNotReviveDeletedCustom() {
        let custom = UUID()
        var local = TrainingData()
        var remote = TrainingData()
        local.deletedCustomWorkoutIDs = [custom]
        local.workoutFavorites = [
            WorkoutFavorite(id: .builtIn(.core), isFavorite: true, updatedAt: now),
            WorkoutFavorite(id: .hiit(.power), isFavorite: true, updatedAt: now)
        ]
        remote.workoutFavorites = [
            WorkoutFavorite(id: .custom(custom), isFavorite: true, updatedAt: now + 20),
            WorkoutFavorite(id: .hiit(.power), isFavorite: false, updatedAt: now + 10),
            WorkoutFavorite(id: .interval(.tabata), isFavorite: true, updatedAt: now)
        ]
        let merged = TrainingMerge.merge(local: local, remote: remote)
        XCTAssertEqual(merged.favoriteWorkoutIDs, [.builtIn(.core), .interval(.tabata)])
        XCTAssertEqual(merged.workoutFavorites, TrainingMerge.merge(local: remote, remote: local).workoutFavorites)
    }
}
