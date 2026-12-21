import HealthKit
import XCTest
@testable import ArizonaFit

final class NutritionAuthorizationTests: XCTestCase {
    func testWaterSetupRequestsOnlyWaterForReadingAndWriting() {
        let types = HealthService.nutritionSetupTypes(for: [.water])
        let water = HKQuantityType(.dietaryWater)

        XCTAssertEqual(types.read, [water])
        XCTAssertEqual(types.toShare, [water])
    }

    func testCaffeineAndFuelingSetupRemainReadOnly() {
        for (metrics, expectedReads): (Set<NutritionMetric>, Set<HKObjectType>) in [
            ([.caffeine], [HKQuantityType(.dietaryCaffeine)]),
            ([.protein, .carbohydrates], [HKQuantityType(.dietaryProtein), HKQuantityType(.dietaryCarbohydrates)])
        ] {
            let types = HealthService.nutritionSetupTypes(for: metrics)

            XCTAssertEqual(types.read, expectedReads)
            XCTAssertTrue(types.toShare.isEmpty)
        }
    }
}
