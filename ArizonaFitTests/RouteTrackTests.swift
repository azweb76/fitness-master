import XCTest
@testable import ArizonaFit

final class RouteTrackTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 3_000_000)
    /// Metres per 0.0001° of latitude on the route's sphere.
    private let step = 6_371_000.0 * .pi / 180 * 0.0001

    private func point(_ index: Int, seconds: TimeInterval? = nil, segment: Int = 0, accuracy: Double = 5) -> RoutePoint {
        RoutePoint(latitude: 33.45 + Double(index) * 0.0001, longitude: -112.07, altitude: nil,
                   timestamp: t0.addingTimeInterval(seconds ?? Double(index) * 4),
                   horizontalAccuracy: accuracy, segment: segment)
    }

    func testFiltersBadReadings() {
        var track = RouteTrack()
        XCTAssertTrue(track.add(point(0)))
        XCTAssertFalse(track.add(point(1, accuracy: 50)), "inaccurate")
        XCTAssertFalse(track.add(point(0, seconds: 8)), "hasn't moved")
        XCTAssertFalse(track.add(point(100, seconds: 12)), "1 km in 12 s is a GPS jump")
        XCTAssertFalse(track.add(point(1, seconds: 0)), "out of order")
        XCTAssertTrue(track.add(point(1)))
        XCTAssertEqual(track.points.count, 2)
    }

    func testDistanceAndSplits() {
        var track = RouteTrack()
        for index in 0...100 { track.add(point(index)) }
        XCTAssertEqual(track.distanceMeters, step * 100, accuracy: 0.5)
        XCTAssertEqual(track.movingSeconds, 400, accuracy: 0.001)

        let splits = track.splits(unitMeters: 1000)
        XCTAssertEqual(splits.count, 2)
        XCTAssertEqual(splits[0].number, 1)
        XCTAssertFalse(splits[0].isPartial)
        XCTAssertEqual(splits[0].seconds, 1000 / step * 4, accuracy: 0.5)
        XCTAssertTrue(splits[1].isPartial)
        XCTAssertEqual(splits[1].meters, step * 100 - 1000, accuracy: 0.5)
        XCTAssertEqual(splits[0].seconds + splits[1].seconds, 400, accuracy: 0.001)

        // Pace: 4 s per ~11.1 m is about 6 minutes per km.
        let pace = track.averagePace(unitMeters: 1000)!
        XCTAssertEqual(pace, 4 / step * 1000, accuracy: 0.5)
        XCTAssertEqual(track.recentPace(unitMeters: 1000)!, pace, accuracy: 0.5)
    }

    func testPausesStartANewSegment() {
        var track = RouteTrack()
        for index in 0...10 { track.add(point(index)) }
        // Walked 0.01° north while paused: no distance or time counts across the gap.
        for index in 110...120 { track.add(point(index, seconds: 600 + Double(index - 110) * 4, segment: 1)) }
        XCTAssertEqual(track.segments.count, 2)
        XCTAssertEqual(track.distanceMeters, step * 20, accuracy: 0.5)
        XCTAssertEqual(track.movingSeconds, 80, accuracy: 0.001)
    }

    func testUnitText() {
        XCTAssertEqual(UnitSystem.metric.paceText(secondsPerUnit: 430), "7:10 /km")
        XCTAssertEqual(UnitSystem.imperial.distanceText(meters: 1609.344 * 2.5), "2.50 mi")
        XCTAssertEqual(UnitSystem.imperial.splitMeters, 1609.344)
    }

    func testRouteComparisonRequiresSimilarGeometryAndReliableReadings() throws {
        let reference = try XCTUnwrap(RouteComparison(RouteTrack(points: (0...100).map { point($0) })))
        let faster = try XCTUnwrap(RouteComparison(RouteTrack(points: (0...100).map {
            point($0, seconds: Double($0) * 3)
        })))
        XCTAssertTrue(reference.matches(faster))
        XCTAssertLessThan(faster.secondsPerMeter, reference.secondsPerMeter)

        let different = try XCTUnwrap(RouteComparison(RouteTrack(points: (20...120).map { point($0) })))
        XCTAssertFalse(reference.matches(different))
        XCTAssertNil(RouteComparison(RouteTrack(points: [point(0), point(100, seconds: 600)])))
        XCTAssertNil(RouteComparison(RouteTrack(points: (0...100).map { point($0, accuracy: 50) })))
    }

    func testSavedRouteEditsSyncAndDeletionWins() {
        let workout = CompletedWorkout(title: "Walk", summary: WorkoutSummary(
            startedAt: t0, endedAt: atEnd, activeSeconds: 400, completedSets: 1, skippedSets: 0,
            volume: 0, endedEarly: false), log: [],
            route: RouteTrack(points: (0...100).map { point($0) }))
        var local = TrainingData()
        local.workouts = [workout]
        local.savedRoutes[workout.id] = SavedRoute(name: "Canal", isFavorite: true, updatedAt: t0)
        var remote = local
        remote.savedRoutes[workout.id] = SavedRoute(name: "Canal walk", isFavorite: false, updatedAt: atEnd)
        XCTAssertEqual(TrainingMerge.merge(local: local, remote: remote).savedRoutes, remote.savedRoutes)
        remote.deletedWorkoutIDs.insert(workout.id)
        XCTAssertTrue(TrainingMerge.merge(local: local, remote: remote).savedRoutes.isEmpty)
    }

    private var atEnd: Date { t0.addingTimeInterval(400) }

    func testOldWorkoutsDecodeWithoutARoute() throws {
        let workout = CompletedWorkout(title: "Walk", summary: WorkoutSummary(
            startedAt: t0, endedAt: t0, activeSeconds: 0, completedSets: 0, skippedSets: 0, volume: 0, endedEarly: false), log: [])
        let data = try JSONEncoder().encode(workout)
        var json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        json.removeValue(forKey: "route")
        let decoded = try JSONDecoder().decode(CompletedWorkout.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(decoded.route)
    }
}
