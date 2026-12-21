import UserNotifications
import XCTest
@testable import ArizonaFit

final class ReminderRoutingTests: XCTestCase {
    func testOnlyOpeningTrainingRemindersRoutesToWorkouts() {
        let sessionID = UUID()
        let scheduled = "scheduled-training-\(sessionID)"
        let open = UNNotificationDefaultActionIdentifier

        XCTAssertEqual(ReminderScheduler.trainingRequest(for: scheduled, action: open),
                       .openTrainingReminder(sessionID: sessionID))
        XCTAssertEqual(ReminderScheduler.trainingRequest(for: ReminderScheduler.identifier, action: open),
                       .openTrainingReminder(sessionID: nil))
        XCTAssertNil(ReminderScheduler.trainingRequest(for: scheduled, action: UNNotificationDismissActionIdentifier))
        XCTAssertNil(ReminderScheduler.trainingRequest(for: "scheduled-training-invalid", action: open))
        XCTAssertNil(ReminderScheduler.trainingRequest(for: "desk-break-2-9", action: open))
        XCTAssertNil(ReminderScheduler.trainingRequest(for: ReminderScheduler.testIdentifier, action: open))
    }
}
