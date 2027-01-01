import XCTest
@testable import ArizonaFit

final class SheetQueueTests: XCTestCase {
    private enum Sheet: Equatable { case exercise, end }
    private let t0 = Date(timeIntervalSinceReferenceDate: 0)

    func testEndStillWorksAfterBeingTappedWhileAnotherSheetOpens() {
        var queue = SheetQueue<Sheet>()
        queue.show(.exercise, at: t0)
        queue.show(.end, at: t0 + 0.2)
        XCTAssertEqual(queue.shown, .exercise)
        queue.close(at: t0 + 3)
        queue.didClose(at: t0 + 3.5)
        XCTAssertNil(queue.shown)
        queue.show(.end, at: t0 + 3.6)
        XCTAssertEqual(queue.shown, .end)
    }

    func testEndTappedWhileAnotherSheetClosesOpensAfterIt() {
        var queue = SheetQueue<Sheet>()
        queue.show(.exercise, at: t0)
        queue.close(at: t0 + 3)
        queue.show(.end, at: t0 + 3.1)
        XCTAssertNil(queue.shown)
        queue.didClose(at: t0 + 3.5)
        XCTAssertEqual(queue.shown, .end)
    }

    func testASheetThatNeverAppearedDoesNotBlockEnd() {
        var queue = SheetQueue<Sheet>()
        queue.show(.exercise, at: t0)
        queue.show(.end, at: t0 + 2)
        XCTAssertEqual(queue.shown, .end)
        // The same sheet asked for again is a new request, or the screen would see no change and do nothing.
        let refused = queue.request
        queue.show(.end, at: t0 + 4)
        XCTAssertEqual(queue.shown, .end)
        XCTAssertNotEqual(queue.request, refused)
        // Closing was never reported either.
        queue.close(at: t0 + 6)
        queue.show(.end, at: t0 + 8)
        XCTAssertEqual(queue.shown, .end)
    }

    func testAWaitingSheetCanBeDropped() {
        var queue = SheetQueue<Sheet>()
        queue.show(.exercise, at: t0)
        queue.close(at: t0 + 3)
        queue.show(.end, at: t0 + 3.1)
        queue.drop(.end, at: t0 + 3.2)
        queue.didClose(at: t0 + 3.5)
        XCTAssertNil(queue.shown)
    }
}
