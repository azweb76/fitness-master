import XCTest
import SwiftUI
import UIKit
@testable import ArizonaFit

final class LandscapeLayoutTests: XCTestCase {
    private let portrait = CGSize(width: 390, height: 844)
    private let landscape = CGSize(width: 844, height: 390)

    func testUprightScenesKeepTheirWidthFraming() {
        XCTAssertEqual(GameArt.unit(portrait, across: 13, tall: 9, wide: 20), 30, accuracy: 0.001)
        XCTAssertEqual(GameArt.unit(portrait, across: 11, tall: 8, wide: 19), 390.0 / 11, accuracy: 0.001)
    }

    func testSidewaysScenesAreFramedByHeight() {
        // Hill climb: 9 units top to bottom, but at least 20 across.
        let hill = GameArt.unit(landscape, across: 13, tall: 9, wide: 20)
        XCTAssertEqual(hill, 844.0 / 20, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(390 / hill, 9)
        // Zombie chase used to be 77 points a unit sideways, with five units of height on screen.
        let zombie = GameArt.unit(landscape, across: 11, tall: 8, wide: 19)
        XCTAssertLessThanOrEqual(zombie, 390.0 / 8 + 0.001)
        XCTAssertGreaterThanOrEqual(390 / zombie, 8)
        // A square-ish iPad in landscape is framed by height too.
        XCTAssertEqual(GameArt.unit(CGSize(width: 1180, height: 820), across: 15, tall: 9, wide: 24), 1180.0 / 24, accuracy: 0.001)
    }

    func testSidewaysUnitsAreNoBiggerThanTheOldWidthFraming() {
        for (across, tall, wide) in [(18.0, 17.0, 30.0), (13, 9, 20), (15, 9, 24), (11, 8, 19)] {
            XCTAssertLessThan(GameArt.unit(landscape, across: across, tall: tall, wide: wide), 844 / across)
        }
    }

    func testIPhonesKeepTheTabBarWhenTurned() {
        XCTAssertFalse(MainTabView.usesSidebar(horizontalSizeClass: .regular, idiom: .phone))
        XCTAssertFalse(MainTabView.usesSidebar(horizontalSizeClass: .compact, idiom: .phone))
        XCTAssertTrue(MainTabView.usesSidebar(horizontalSizeClass: .regular, idiom: .pad))
        XCTAssertFalse(MainTabView.usesSidebar(horizontalSizeClass: .compact, idiom: .pad))
    }
}
