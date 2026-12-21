import XCTest
@testable import ArizonaFit

final class TrainingGoalSyncTests: XCTestCase {
    func testActiveGoalSurvivesLaterUnrelatedProfileEditAcrossDevices() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var original = TrainingData()
        original.program = Program(title: "Foundations", weeks: [], level: .foundations)
        original.programStartedAt = start
        original.profileUpdatedAt = start

        var changedBlock = original
        changedBlock.profile.goal = .fiveK
        changedBlock.profileUpdatedAt = start + 60
        changedBlock.program = Program(title: "5K preparation", weeks: [], level: .foundations, goal: .fiveK)
        changedBlock.programStartedAt = start + 60

        var changedSettings = original
        changedSettings.profile.units = .metric
        changedSettings.profileUpdatedAt = start + 120

        for merged in [TrainingMerge.merge(local: changedBlock, remote: changedSettings),
                       TrainingMerge.merge(local: changedSettings, remote: changedBlock)] {
            XCTAssertEqual(merged.profile.units, .metric)
            XCTAssertEqual(merged.profile.goal, .fiveK)
            XCTAssertEqual(merged.program, changedBlock.program)
        }
    }
}
