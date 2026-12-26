import XCTest
@testable import AquaticPark

/// Which water quality sample counts at a time.
final class QualityBandTests: XCTestCase {
    func testTheSampleInEffectAtATime() {
        let samples = [CitySample(value: "130", date: "2026-12-14", over: true), CitySample(value: "<10", date: "2026-12-07", over: false)]
        var cal = Calendar(identifier: .gregorian); cal.timeZone = sfTimeZone
        let at = { (day: Int, hour: Int) in cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))! }
        XCTAssertEqual(QualityBand.sample(samples, at: at(13, 23))?.value, "<10")
        XCTAssertEqual(QualityBand.sample(samples, at: at(14, 0))?.value, "130")
        XCTAssertNil(QualityBand.sample(samples, at: at(6, 12)), "nothing before the first sample")
        XCTAssertEqual(Parsers.sampledAgo("2026-12-14", now: at(16, 20)), "Sampled 2d ago")
    }
}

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
