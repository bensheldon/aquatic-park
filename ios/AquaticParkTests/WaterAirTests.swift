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
        XCTAssertEqual(good.water, .init(text: "52", color: Palette.green, age: "3d ago"))
        XCTAssertEqual(good.air, .init(text: "38", color: Palette.aqi(.good)))
        let bad = WaterAir(glance(value: "231", over: true, aqi: 162))
        XCTAssertEqual(bad.water, .init(text: "231", color: Palette.red, bad: true, age: "3d ago"))
        XCTAssertEqual(bad.air, .init(text: "162", color: Palette.aqi(.unhealthy), bad: true))
        XCTAssertFalse(WaterAir(glance(aqi: 100)).air.bad)
        XCTAssertTrue(WaterAir(glance(aqi: 101)).air.bad)
    }

    func testABeachWarningTakesTheSamplesPlace() {
        XCTAssertEqual(WaterAir(glance(warning: .posted)).water, .init(text: "Unsafe", color: Palette.amber, bad: true, warning: true))
        XCTAssertEqual(WaterAir(glance(sample: nil, warning: .discharge)).water, .init(text: "Unsafe", color: Palette.red, bad: true, warning: true))
        XCTAssertFalse(WaterAir.spoken(glance(warning: .discharge)).contains("52"))
        XCTAssertTrue(WaterAir.spoken(glance(warning: .posted)).hasPrefix("Beach warning: \(BeachWarning.posted.name),"))
        XCTAssertTrue(WaterAir.spoken(glance(warning: .discharge)).hasPrefix("Beach warning: \(BeachWarning.discharge.name),"))
        XCTAssertNotEqual(BeachWarning.posted.name, BeachWarning.discharge.name)
    }

    func testTheSamplesAgeAlwaysShows() {
        func age(_ date: String) -> String? { WaterAir(glance(sample: date)).water.age }
        XCTAssertEqual(["2026-12-24", "2026-12-23", "2026-12-14", "2026-12-12"].map(age), ["today", "1d ago", "10d ago", "12d ago"])
        XCTAssertNil(WaterAir(glance(warning: .posted)).water.age, "a warning isn't a sample")
        XCTAssertNil(WaterAir(glance()).air.age)
    }

    func testASampleOver10DaysOldIsAGrayDashWithItsAge() {
        XCTAssertEqual(WaterAir(glance(sample: "2026-12-14")).water.text, "52", "10 days old")
        XCTAssertEqual(WaterAir(glance(sample: "2026-12-13", value: "231", over: true)).water, .init(age: "11d ago"))
    }

    func testMissingDataIsAGrayDash() {
        XCTAssertEqual(WaterAir(glance(sample: nil, aqi: nil)).water, .init())
        XCTAssertEqual(WaterAir(glance(sample: nil, aqi: nil)).air, .init())
    }

    func testVoiceOverSaysTheSamplesAge() {
        XCTAssertEqual(WaterAir.spoken(glance()), "Water quality 52 MPN, good, sampled 3 days ago, Air quality index 38, good")
        XCTAssertTrue(WaterAir.spoken(glance(sample: "2026-12-24")).contains("sampled today"))
        XCTAssertTrue(WaterAir.spoken(glance(sample: "2026-12-23")).contains("sampled 1 day ago"))
        XCTAssertEqual(WaterAir.spoken(glance(sample: "2026-12-12")), "No recent water quality, last sampled 12 days ago, Air quality index 38, good")
        XCTAssertTrue(WaterAir.spoken(glance(sample: nil, aqi: nil)).contains("No water quality"))
    }

    func testLongCountsAreInThousands() {
        XCTAssertEqual(["<10", "1046", "24196", ">24196"].map(WaterAir.short), ["<10", "1046", "24k", ">24k"])
    }
}
