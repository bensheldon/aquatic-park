import XCTest
@testable import AquaticPark

final class ParserTests: XCTestCase {
    private func data(_ s: String) -> Data { Data(s.utf8) }

    func testTideHiLoAndCosineCurve() throws {
        let json = #"{"predictions":[{"t":"2026-12-12 04:31","type":"H","v":"5.12"},{"t":"2026-12-12 10:31","type":"L","v":"1.12"}]}"#
        let hl = try Parsers.tideHiLo(data(json))
        XCTAssertEqual(hl.count, 2)
        XCTAssertEqual(hl[0].type, "H")
        XCTAssertEqual(hl[0].v, 5.12, accuracy: 0.001)
        let curve = Parsers.curveFromHiLo(hl)
        XCTAssertEqual(curve.count, 37) // 6 h every 10 min + final point
        XCTAssertEqual(curve.first!.v, 5.12, accuracy: 0.001)
        XCTAssertEqual(curve[18].v, 3.12, accuracy: 0.001) // midpoint
        XCTAssertEqual(curve.last!.v, 1.12, accuracy: 0.001)
    }

    func testNOAATimesAreSanFrancisco() {
        let d = Parsers.noaaTime("2026-12-12 04:31")!
        XCTAssertEqual(d, ISO8601DateFormatter().date(from: "2026-12-12T12:31:00Z"))
        XCTAssertEqual(Parsers.clock(d), "4:31a")
    }

    func testCurrents() throws {
        let curve = #"{"current_predictions":{"cp":[{"Time":"2026-12-12 00:00","Velocity_Major":-1.4},{"Time":"2026-12-12 00:30","Velocity_Major":0.25}]}}"#
        let pts = try Parsers.currentCurve(data(curve))
        XCTAssertEqual(pts.map(\.v), [-1.4, 0.25])
        let events = #"{"current_predictions":{"cp":[{"Time":"2026-12-12 01:12","Type":"slack","Velocity_Major":0},{"Time":"2026-12-12 04:00","Type":"flood","Velocity_Major":2.1}]}}"#
        let ev = try Parsers.currentEvents(data(events))
        XCTAssertEqual(ev.map(\.type), ["slack", "flood"])
        XCTAssertEqual(Parsers.interp(pts, at: pts[0].t.addingTimeInterval(900)), -0.575, accuracy: 0.001)
    }

    func testWaterTempRequiresRecentReading() throws {
        let json = #"{"data":[{"t":"2026-12-12 09:00","v":"54.3"}]}"#
        let t = Parsers.noaaTime("2026-12-12 10:00")!
        XCTAssertEqual(try Parsers.waterTemp(data(json), now: t), 54.3)
        XCTAssertNil(try Parsers.waterTemp(data(json), now: t.addingTimeInterval(3 * 3600)))
        XCTAssertThrowsError(try Parsers.waterTemp(data(#"{"error":{"message":"No data"}}"#)))
    }

    func testHourlyForecast() throws {
        let json = #"{"properties":{"periods":[{"startTime":"2026-12-12T08:00:00-08:00","temperature":54,"windDirection":"WNW","windSpeed":"15 mph","shortForecast":"Partly Sunny"}]}}"#
        let h = try Parsers.hourly(data(json))
        XCTAssertEqual(h, [HourForecast(t: Parsers.isoTime("2026-12-12T16:00:00Z")!, temp: 54, wind: "WNW 15", sky: "Partly Sunny")])
    }

    func testGridExpandsDurationsAndConvertsCelsius() throws {
        let json = #"{"properties":{"temperature":{"values":[{"validTime":"2026-12-12T08:00:00+00:00/PT3H","value":10},{"validTime":"2026-12-12T11:00:00+00:00/PT1H","value":null}]},"probabilityOfPrecipitation":{"values":[{"validTime":"2026-12-12T08:00:00+00:00/P1DT2H","value":40}]},"windSpeed":{"values":[{"validTime":"2026-12-12T08:00:00+00:00/PT2H","value":20}]}}}"#
        let g = try Parsers.grid(data(json))
        XCTAssertEqual(g.temps.count, 3)
        XCTAssertEqual(g.temps[0].v, 50, accuracy: 0.001)
        XCTAssertEqual(g.temps[2].t.timeIntervalSince(g.temps[0].t), 7200)
        XCTAssertEqual(g.rain.count, 26)
        XCTAssertEqual(g.windMph.count, 2)
        XCTAssertEqual(g.windMph[0].v, 12.43, accuracy: 0.01) // 20 km/h
        XCTAssertEqual(Parsers.durationHours("PT0H"), 1)
    }

    func testObservationsMerge() throws {
        let json = #"{"features":[{"properties":{"timestamp":"2026-12-12T10:00:00+00:00","temperature":{"value":12}}},{"properties":{"timestamp":"2026-12-12T09:00:00+00:00","temperature":{"value":null}}},{"properties":{"timestamp":"2026-12-12T08:00:00+00:00","temperature":{"value":10}}}]}"#
        let obs = try Parsers.observations(data(json))
        XCTAssertEqual(obs.map { $0.v.rounded() }, [50, 54]) // oldest first, nulls skipped
        let forecast = [Point(t: Parsers.isoTime("2026-12-12T10:00:00Z")!, v: 55)]
        XCTAssertEqual(Parsers.mergeTemps(observed: obs, forecast: forecast).map { $0.v.rounded() }, [50, 55])
    }

    func testDataSF() throws {
        let over = try Parsers.dataSF(data(#"[{"source":"BAY#211_SL","sample_date":"2026-12-07T00:00:00.000","analyte":"ENTERO","data":"131"}]"#))
        XCTAssertEqual(over, CitySample(value: "131", date: "2026-12-07", over: true))
        let lt = try Parsers.dataSF(data(#"[{"sample_date":"2026-12-07T00:00:00.000","data":"<10"}]"#))
        XCTAssertEqual(lt?.over, false)
        XCTAssertNil(try Parsers.dataSF(data("[]")))
    }

    func testReplayUsesLatestDate() throws {
        let json = #"{"days":[],"stations":{"BAY#211_SL":{"2026-12-11":"posted","2026-12-12":"safe"}}}"#
        XCTAssertEqual(try Parsers.replayStatus(data(json)), "safe")
    }

    func testSurfrider() throws {
        let json = #"{"limit":104,"caution":36,"sites":[{"key":"X"},{"key":"BAY#211_SL","value":52,"date":"2026-12-10","stale":false,"over":false,"caution":true}]}"#
        let s = try Parsers.surfrider(data(json))
        XCTAssertEqual(s, SurfriderSample(value: 52, date: "2026-12-10", over: false, caution: true, stale: false))
    }

    func testStreamID() {
        XCTAssertEqual(Parsers.streamID(fromHTML: #"<iframe src="https://www.youtube.com/embed/abcDEF12_-x?autoplay=1">"#), "abcDEF12_-x")
        XCTAssertNil(Parsers.streamID(fromHTML: "<html></html>"))
    }

    func testSampledAgo() {
        let now = Parsers.noaaTime("2026-12-12 20:00")!
        XCTAssertEqual(Parsers.sampledAgo("2026-12-12", now: now), "Sampled today")
        XCTAssertEqual(Parsers.sampledAgo("2026-12-07", now: now), "Sampled 5d ago")
    }
}

final class APIParserTests: XCTestCase {
    func testParsesTheAPIFixture() throws {
        let url = Bundle(for: Self.self).url(forResource: "latest", withExtension: "json")!
        let f = try ParsedFeeds(api: Data(contentsOf: url))
        XCTAssertFalse(f.current?.isEmpty ?? true)
        XCTAssertFalse(f.currentEvents?.isEmpty ?? true)
        XCTAssertFalse(f.tide?.isEmpty ?? true)
        XCTAssertFalse(f.hours?.isEmpty ?? true)
        XCTAssertFalse(f.tempF?.isEmpty ?? true)
        XCTAssertNotNil(f.waterTempF)
        XCTAssertNotNil(f.citySample)
        XCTAssertNotNil(f.streamID)
        XCTAssertEqual(f.failed, [])
    }

    func testMissingSectionsAreNil() throws {
        let f = try ParsedFeeds(api: Data(#"{"version":1,"generatedAt":"2026-12-13T19:00:00Z","futureThing":{}}"#.utf8))
        XCTAssertNil(f.current)
        XCTAssertNil(f.tide)
        XCTAssertNil(f.waterTempF)
    }
}
