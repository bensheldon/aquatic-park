import XCTest
@testable import AquaticPark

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

    func testReadsTheBeachStatusAndItsDay() throws {
        let f = try ParsedFeeds(api: Data(#"{"version":1,"quality":{"cityStatus":{"status":"posted","date":"2026-12-24"}}}"#.utf8))
        XCTAssertEqual(f.cityStatus, "posted")
        XCTAssertEqual(f.cityStatusDate, "2026-12-24")
    }

    func testReadsTheSources() throws {
        let json = #"{"version":1,"sources":[{"name":"nws-grid","displayName":"NWS forecast details","provider":"National Weather Service","source":"x","usage":"Rain chance","fetchedAt":"2026-12-19T17:55:00Z"},{"name":"serc-embed","displayName":"SERC webcam","provider":"SERC","source":"y","usage":"Webcam","fetchedAt":null}]}"#
        let f = try ParsedFeeds(api: Data(json.utf8))
        XCTAssertEqual(f.sources?.map(\.displayName), ["NWS forecast details", "SERC webcam"])
        XCTAssertEqual(f.sources?.first?.fetchedAt, Parsers.isoTime("2026-12-19T17:55:00Z"))
        XCTAssertNil(f.sources?.last?.fetchedAt, "never fetched")
    }

    func testMissingSectionsAreNil() throws {
        let f = try ParsedFeeds(api: Data(#"{"version":1,"generatedAt":"2026-12-13T19:00:00Z","futureThing":{}}"#.utf8))
        XCTAssertNil(f.current)
        XCTAssertNil(f.tide)
        XCTAssertNil(f.waterTempF)
    }
}
