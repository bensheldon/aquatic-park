import XCTest
@testable import AquaticPark

final class AirQualityTests: XCTestCase {
    func testEPACategories() {
        XCTAssertEqual(AirQualityCategory(aqi: 0), .good)
        XCTAssertEqual(AirQualityCategory(aqi: 50), .good)
        XCTAssertEqual(AirQualityCategory(aqi: 51), .moderate)
        XCTAssertEqual(AirQualityCategory(aqi: 150), .sensitive)
        XCTAssertEqual(AirQualityCategory(aqi: 200), .unhealthy)
        XCTAssertEqual(AirQualityCategory(aqi: 300), .veryUnhealthy)
        XCTAssertEqual(AirQualityCategory(aqi: 301), .hazardous)
    }
}
