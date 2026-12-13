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
        let now = Parsers.noaaTime("2026-12-12 10:30")!
        let ticks = TimeAxis(now: now, left: 0, right: 1).hours { $0 % 6 == 0 }
        XCTAssertEqual(ticks.map(\.1), [0, 6, 12, 18, 0, 6, 12, 18])
        XCTAssertEqual(hourTickLabel(ticks[0].0, 0), "Sat")
        XCTAssertEqual(hourTickLabel(ticks[1].0, 6), "6a")
        XCTAssertEqual(hourTickLabel(ticks[3].0, 18), "6p")
    }

    func testNOAABeginDateAcrossDST() {
        // 2026-11-01 is the fall-back day in SF; 12 h before 10:00 PST is 23:00 PDT the day before.
        let now = Parsers.noaaTime("2026-11-01 10:00")!
        XCTAssertEqual(Parsers.noaaBeginDate(hoursBack: 12, now: now), "20261031 23:00")
    }

    func testSkySymbols() {
        let noon = Parsers.noaaTime("2026-12-12 12:00")!, night = Parsers.noaaTime("2026-12-12 22:00")!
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
        XCTAssertEqual(WaterQuality(cityStatus: "safe", city: nil, surfrider: fresh), .good)
        XCTAssertEqual(WaterQuality(cityStatus: "posted", city: nil, surfrider: fresh), .caution)
        XCTAssertEqual(WaterQuality(cityStatus: "safe", city: CitySample(value: "200", date: "", over: true), surfrider: fresh), .unsafe)
        var stale = fresh; stale.over = true; stale.stale = true
        XCTAssertEqual(WaterQuality(cityStatus: nil, city: nil, surfrider: stale), .unknown)
    }
}
