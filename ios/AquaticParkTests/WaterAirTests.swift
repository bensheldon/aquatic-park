import XCTest
@testable import AquaticPark

/// The watch's water and air quality complication (ios/BEHAVIOR.md, "Watch").
final class WaterAirTests: XCTestCase {
    /// Noon in San Francisco on December 24, 2026.
    private func glance(sample: String? = "2026-12-21", value: String = "52", over: Bool = false, warning: BeachWarning? = nil, aqi: Int? = 38) -> Glance {
        var g = Glance.sample
        g.time = ISO8601DateFormatter().date(from: "2026-12-24T20:00:00Z")!
        g.quality = sample.map { CitySample(value: value, date: $0, over: over) }
        g.warning = warning; g.aqi = aqi
        return g
    }

    func testGoodResultsAreNumbersAndBadOnesFillTheirHalf() {
        let good = WaterAir(glance())
        XCTAssertEqual(good.water, .init(text: "52", color: Palette.green))
        XCTAssertEqual(good.air, .init(text: "38", color: Palette.aqi(.good)))
        let bad = WaterAir(glance(value: "231", over: true, aqi: 162))
        XCTAssertEqual(bad.water, .init(text: "231", color: Palette.red, bad: true))
        XCTAssertEqual(bad.air, .init(text: "162", color: Palette.aqi(.unhealthy), bad: true))
        XCTAssertFalse(WaterAir(glance(aqi: 100)).air.bad)
        XCTAssertTrue(WaterAir(glance(aqi: 101)).air.bad)
    }

    func testABeachWarningTakesTheSamplesPlace() {
        XCTAssertEqual(WaterAir(glance(warning: .posted)).water, .init(text: "Posted", color: Palette.amber, bad: true, warning: true))
        XCTAssertEqual(WaterAir(glance(sample: nil, warning: .discharge)).water, .init(text: "Unsafe", color: Palette.red, bad: true, warning: true))
        XCTAssertFalse(WaterAir.spoken(glance(warning: .discharge)).contains("52"))
    }

    func testAnOldSampleOrMissingDataIsAGrayDash() {
        XCTAssertEqual(WaterAir(glance(sample: "2026-12-14")).water.text, "52", "10 days old")
        XCTAssertEqual(WaterAir(glance(sample: "2026-12-13", value: "231", over: true)).water, .init(), "11 days old")
        XCTAssertEqual(WaterAir(glance(sample: nil, aqi: nil)).water, .init())
        XCTAssertEqual(WaterAir(glance(sample: nil, aqi: nil)).air, .init())
    }

    func testLongCountsAreInThousands() {
        XCTAssertEqual(["<10", "1046", "24196", ">24196"].map(WaterAir.short), ["<10", "1046", "24k", ">24k"])
    }
}
