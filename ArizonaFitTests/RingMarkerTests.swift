import XCTest
@testable import ArizonaFit

final class RingMarkerTests: XCTestCase {
    private let size = CGSize(width: 24, height: 24)

    private func assertPoint(_ fraction: Double, _ x: CGFloat, _ y: CGFloat, line: UInt = #line) {
        let point = RingMarker.point(fraction: fraction, in: size)
        XCTAssertEqual(point.x, x, accuracy: 0.001, line: line)
        XCTAssertEqual(point.y, y, accuracy: 0.001, line: line)
    }

    func testDotGoesClockwiseFromTheTop() {
        assertPoint(0, 12, 0)
        assertPoint(0.25, 24, 12)
        assertPoint(0.5, 12, 24)
        assertPoint(0.75, 0, 12)
        assertPoint(1, 12, 0)
    }

    func testDotStaysOnTheRing() {
        assertPoint(-0.2, 12, 0)
        assertPoint(1.4, 12, 0)
        assertPoint(.nan, 12, 0)
        // A ring that isn't square uses the smaller side.
        let point = RingMarker.point(fraction: 0.25, in: CGSize(width: 40, height: 24))
        XCTAssertEqual(point.x, 32, accuracy: 0.001)
        XCTAssertEqual(point.y, 12, accuracy: 0.001)
    }
}
