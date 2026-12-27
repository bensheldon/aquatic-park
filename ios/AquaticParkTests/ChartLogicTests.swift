import XCTest
@testable import AquaticPark

final class ChartLogicTests: XCTestCase {
    func testWindowIs12hBackTo36hAhead() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let r = Window.range(now: now)
        XCTAssertEqual(now.timeIntervalSince(r.lowerBound), 12 * 3600)
        XCTAssertEqual(r.upperBound.timeIntervalSince(now), 36 * 3600)
    }

    func testTimeAxisPutsNowAtOneQuarter() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let axis = TimeAxis(now: now, left: 0, right: 480)
        XCTAssertEqual(axis.x(now), 120, accuracy: 0.001)
        XCTAssertEqual(axis.x(axis.t0), 0, accuracy: 0.001)
        XCTAssertFalse(axis.contains(now.addingTimeInterval(37 * 3600)))
    }

    func testSixHourTicksAreSFHours() {
        let now = sfTime("2026-12-12 10:30")
        let ticks = TimeAxis(now: now, left: 0, right: 1).hours { $0 % 6 == 0 }
        XCTAssertEqual(ticks.map(\.1), [0, 6, 12, 18, 0, 6, 12, 18])
        XCTAssertEqual(hourTickLabel(ticks[0].0, 0), "Sat")
        XCTAssertEqual(hourTickLabel(ticks[1].0, 6), "6a")
        XCTAssertEqual(hourTickLabel(ticks[3].0, 18), "6p")
    }

    func testSkySymbols() {
        let noon = sfTime("2026-12-12 12:00"), night = sfTime("2026-12-12 22:00")
        XCTAssertEqual(symbol(for: "Chance Light Rain", at: noon), "cloud.rain.fill")
        XCTAssertEqual(symbol(for: "Partly Cloudy", at: night), "cloud.moon.fill")
        XCTAssertEqual(symbol(for: "Patchy Fog", at: noon), "cloud.fog.fill")
        XCTAssertEqual(symbol(for: "Sunny", at: noon), "sun.max.fill")
    }

    func testInterpClampsOutsideRange() {
        let a = Date(timeIntervalSince1970: 0)
        let pts = [Point(t: a, v: 1), Point(t: a + 3600, v: 3)]
        XCTAssertEqual(Parsers.interp(pts, at: a - 100), 1)
        XCTAssertEqual(Parsers.interp(pts, at: a + 9999), 3)
        XCTAssertEqual(Parsers.interp([], at: a), 0)
    }

    func testWaterQualityTakesTheWorstSource() {
        let fresh = SurfriderSample(value: 20, date: nil, over: false, caution: false, stale: false)
        let safe = BeachStatus(days: 0, safe: true)
        XCTAssertEqual(WaterQuality(beach: safe, city: nil, surfrider: fresh), .good)
        XCTAssertEqual(WaterQuality(beach: BeachStatus(), city: nil, surfrider: fresh), .unknown, "a sample alone isn't good")
        func warned(_ w: BeachWarning) -> WaterQuality { WaterQuality(beach: BeachStatus(warning: w, days: 0), city: nil, surfrider: fresh) }
        XCTAssertEqual(BeachWarning.allCases.map(warned), [.caution, .unsafe, .unsafe, .caution])
        XCTAssertEqual(WaterQuality(beach: safe, city: CitySample(value: "200", date: "", over: true), surfrider: fresh), .unsafe)
        var stale = fresh; stale.over = true; stale.stale = true
        XCTAssertEqual(WaterQuality(beach: BeachStatus(), city: nil, surfrider: stale), .unknown)
    }

    func testSunTimesForAquaticPark() {
        // Dec 13, 2026 in SF: sunrise ~7:17 AM, sunset ~4:52 PM, nautical dawn ~6:12 AM (PST). The sun rises and
        // sets at -0.833° (refraction and its radius), and nautical dawn is at -12°. Within 1°, about 5 minutes.
        XCTAssertEqual(Sun.altitude(at: sfTime("2026-12-13 07:17")), -0.833, accuracy: 1)
        XCTAssertEqual(Sun.altitude(at: sfTime("2026-12-13 16:52")), -0.833, accuracy: 1)
        XCTAssertEqual(Sun.altitude(at: sfTime("2026-12-13 06:12")), -12, accuracy: 1)
        XCTAssertGreaterThan(Sun.altitude(at: sfTime("2026-12-13 12:00")), 25)
        XCTAssertLessThan(Sun.altitude(at: sfTime("2026-12-13 00:00")), -50)
    }

    func testCompassDegrees() {
        XCTAssertEqual(Parsers.compassDegrees("N"), 0)
        XCTAssertEqual(Parsers.compassDegrees("E"), 90)
        XCTAssertEqual(Parsers.compassDegrees("WNW"), 292.5)
        XCTAssertNil(Parsers.compassDegrees(""))
    }
}
