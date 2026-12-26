import XCTest
@testable import AquaticPark

/// A San Francisco time, "yyyy-MM-dd HH:mm", for tests.
func sfTime(_ s: String) -> Date {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = sfTimeZone; f.dateFormat = "yyyy-MM-dd HH:mm"
    return f.date(from: s)!
}

/// The helpers the app uses on the API's data. The API's own specs test the feed parsers.
final class ParserTests: XCTestCase {
    func testCosineCurveBetweenHighAndLow() {
        let hl = [Event(t: sfTime("2026-12-12 04:31"), type: "H", v: 5.12), Event(t: sfTime("2026-12-12 10:31"), type: "L", v: 1.12)]
        let curve = Parsers.curveFromHiLo(hl)
        XCTAssertEqual(curve.count, 37) // 6 h every 10 min + final point
        XCTAssertEqual(curve.first!.v, 5.12, accuracy: 0.001)
        XCTAssertEqual(curve[18].v, 3.12, accuracy: 0.001) // midpoint
        XCTAssertEqual(curve.last!.v, 1.12, accuracy: 0.001)
    }

    func testClockIsSanFrancisco() {
        XCTAssertEqual(Parsers.clock(sfTime("2026-12-12 04:31")), "4:31a")
    }

    func testInterp() {
        let pts = [Point(t: sfTime("2026-12-12 00:00"), v: -1), Point(t: sfTime("2026-12-12 01:00"), v: 1)]
        XCTAssertEqual(Parsers.interp(pts, at: sfTime("2026-12-12 00:15")), -0.5, accuracy: 0.001)
    }

    func testStationTemperaturesOnlyFillInBeforeTheForecastStarts() {
        let obs = [Point(t: sfTime("2026-12-12 01:00"), v: 50), Point(t: sfTime("2026-12-12 02:00"), v: 51)]
        let forecast = [Point(t: sfTime("2026-12-12 02:00"), v: 55)]
        XCTAssertEqual(Parsers.mergeTemps(observed: obs, forecast: forecast).map(\.v), [50, 55])
    }

    func testWindIsInKnots() {
        XCTAssertEqual(Parsers.knots(15), 13)
        let f = try? ParsedFeeds(api: Data(#"{"version":1,"weather":{"hourly":[{"t":"2026-12-19T18:00:00Z","temp":55,"windDir":"W","windMph":15,"sky":"Sunny"}]}}"#.utf8))
        XCTAssertEqual(f?.hours?.first?.wind, "W 13", "the API's mph, shown in knots")
    }

    func testSampledAgo() {
        let now = sfTime("2026-12-12 20:00")
        XCTAssertEqual(Parsers.sampledAgo("2026-12-12", now: now), "Sampled today")
        XCTAssertEqual(Parsers.sampledAgo("2026-12-07", now: now), "Sampled 5d ago")
    }
}
