import XCTest
@testable import AquaticPark

/// The water and air quality on the watch's complication and the rectangular lock screen widget (ios/BEHAVIOR.md, "Watch" and "Widgets").
final class WaterAirTests: XCTestCase {
    /// Noon in San Francisco on December 24, 2026.
    private func glance(sample: String? = "2026-12-21", value: String = "52", over: Bool = false, warning: BeachWarning? = nil, aqi: Int? = 38) -> Glance {
        var g = Glance.sample
        g.time = ISO8601DateFormatter().date(from: "2026-12-24T20:00:00Z")!
        // The sample's next events are at the real time plus a while, so give them fixed times too: 1:30 and 2:30 pm.
        g.next = Event(t: g.time + 5400, type: "flood", v: 2.1); g.nextTide = Event(t: g.time + 9000, type: "H", v: 5.6)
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
        XCTAssertEqual(WaterAir(glance(warning: .posted)).water, .init(text: "Unsafe", color: Palette.amber, bad: true, warning: true, age: "today"))
        XCTAssertEqual(WaterAir(glance(sample: nil, warning: .discharge)).water, .init(text: "Unsafe", color: Palette.red, bad: true, warning: true, age: "today"))
        XCTAssertFalse(WaterAir.spoken(glance(warning: .discharge)).contains("52"))
        XCTAssertTrue(WaterAir.spoken(glance(warning: .posted)).hasPrefix("Beach warning: Unsafe, ‘No Swimming’ signs posted, as of today,"))
        XCTAssertTrue(WaterAir.spoken(glance(warning: .discharge)).hasPrefix("Beach warning: Unsafe, sewage discharge, as of today,"))
        XCTAssertEqual(WaterAir(glance(warning: .closed)).water.text, "Closed")
    }

    func testTheSamplesAgeAlwaysShows() {
        func age(_ date: String) -> String? { WaterAir(glance(sample: date)).water.age }
        XCTAssertEqual(["2026-12-24", "2026-12-23", "2026-12-14", "2026-12-12"].map(age), ["today", "1d ago", "10d ago", "12d ago"])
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

    func testOneLineHasTheValueAndItsAge() {
        func line(_ g: Glance) -> String { WaterAir(g).water.line }
        XCTAssertEqual(line(glance()), "52 · 3d ago")
        XCTAssertEqual(line(glance(warning: .posted)), "Unsafe · today", "the warning takes the count's place")
        XCTAssertEqual(line(glance(sample: "2026-12-12")), "– 12d ago", "too old to show its count")
        XCTAssertEqual(line(glance(sample: nil)), "–")
        XCTAssertEqual(WaterAir(glance()).air.line, "38")
    }

    func testOnlyMissingDataLeavesOutTheLine() {
        XCTAssertFalse(WaterAir(glance(sample: nil, aqi: nil)).hasData)
        XCTAssertTrue(WaterAir(glance(sample: "2026-12-12", aqi: nil)).hasData, "an old sample's age still shows")
        XCTAssertTrue(WaterAir(glance(sample: nil)).hasData)
    }

    func testVoiceOverSaysTheCurrentThenTheWaterAndAirWithAnyWarningOnceAndFirst() {
        XCTAssertTrue(glance().spokenWithWaterAir.hasPrefix("Building flood at 1.3 kt, next: Max flood"))
        XCTAssertTrue(glance().spokenWithWaterAir.contains("1:30"), "the next event's time is fixed")
        XCTAssertTrue(glance().spokenWithWaterAir.hasSuffix(", Water quality 52 MPN, good, sampled 3 days ago, Air quality index 38, good"))
        let warned = glance(warning: .discharge).spokenWithWaterAir
        XCTAssertTrue(warned.hasPrefix("Beach warning: Unsafe, sewage discharge, as of today, Building flood"))
        XCTAssertEqual(warned.components(separatedBy: "Beach warning").count, 2)
        XCTAssertTrue(warned.hasSuffix(", Air quality index 38, good"))
        XCTAssertFalse(warned.contains("52 MPN"))
    }

    func testLongCountsAreInThousands() {
        XCTAssertEqual(["<10", "1046", "24196", ">24196"].map(WaterAir.short), ["<10", "1046", "24k", ">24k"])
    }
}
