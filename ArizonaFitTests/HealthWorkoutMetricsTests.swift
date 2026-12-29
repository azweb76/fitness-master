import XCTest
@testable import ArizonaFit

final class HealthWorkoutMetricsTests: XCTestCase {
    func testChartsUseActiveWorkoutSamplesAndKeepPausesSeparate() throws {
        let start = Date(timeIntervalSince1970: 100)
        func reading(_ from: TimeInterval, _ to: TimeInterval, _ value: Double) -> HealthWorkoutMetrics.Reading {
            .init(interval: DateInterval(start: start + from, end: start + to), value: value)
        }
        let metrics = HealthWorkoutMetrics(
            heartRate: [reading(0, 0, 120), reading(5, 5, 130), reading(10, 10, 195), reading(20, 20, 125), reading(25, 25, 130)],
            distance: [reading(0, 5, 25), reading(2, 7, 25), reading(5, 22, 100), reading(20, 25, 25)],
            speed: [], power: [reading(5, 5, 110), reading(10, 10, 300), reading(25, 25, 150)],
            activeIntervals: [DateInterval(start: start, duration: 8), DateInterval(start: start + 20, duration: 10)])

        XCTAssertEqual(metrics.distanceTimeline.map(\.value), [25, 50])
        XCTAssertEqual(metrics.distanceTimeline.map(\.segment), [0, 1])
        XCTAssertEqual(metrics.speed.map(\.value), [5, 5])
        XCTAssertEqual(metrics.power.map(\.value), [110, 150])
        XCTAssertEqual(metrics.averagePower, 130)
        XCTAssertEqual(metrics.peakPower, 150)
        XCTAssertEqual(metrics.zones(maxHeartRate: 200)?.zoneSeconds[2], 10)
        XCTAssertEqual(metrics.cardioScore.points.map(\.segment), [0, 1])
        XCTAssertEqual(try XCTUnwrap(metrics.cardioScore.value), 130 / 0.3, accuracy: 0.001)
    }

    func testAWorkoutTotalDoesNotInventAnOverTimeChart() {
        let interval = DateInterval(start: Date(timeIntervalSince1970: 100), duration: 1800)
        let metrics = HealthWorkoutMetrics(heartRate: [.init(interval: interval, value: 120)],
                                           distance: [.init(interval: interval, value: 5000)], speed: [], power: [],
                                           activeIntervals: [interval])
        XCTAssertTrue(metrics.distanceTimeline.isEmpty)
        XCTAssertTrue(metrics.speed.isEmpty)
        XCTAssertTrue(metrics.cardioScore.points.isEmpty)
        XCTAssertNil(metrics.zones(maxHeartRate: 190))
    }
}
