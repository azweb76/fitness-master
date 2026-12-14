import XCTest
@testable import FitnessMaster

@MainActor
final class AppModelTests: XCTestCase {
    func testDailyGoalDefaultsAndPersists() {
        let suite = "AppModelTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let model = AppModel(defaults: defaults)
        XCTAssertEqual(model.dailyGoalMinutes, AppModel.defaultDailyGoalMinutes)

        model.dailyGoalMinutes = 45
        XCTAssertEqual(AppModel(defaults: defaults).dailyGoalMinutes, 45)
    }
}
