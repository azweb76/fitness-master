import XCTest
@testable import ArizonaFit

final class WorkoutDiscoveryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testStableIdentitySurvivesNewEquipmentAndClassRegeneration() throws {
        let a = WorkoutCatalog(data: TrainingData(), classMinutes: 30, now: now)
        var equipped = TrainingData()
        equipped.profile.equipment = [.gym]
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
