import XCTest
@testable import AquaticPark

/// Water quality samples behind the water temperature chart (ios/BEHAVIOR.md, "Data").
final class QualityBandTests: XCTestCase {
    func testFullColorOnTheSampleDayFadingOverAWeek() {
        XCTAssertEqual(QualityBand.opacity(age: 0), 1)
        XCTAssertEqual(QualityBand.opacity(age: 3.5 * 86400), 0.625, accuracy: 0.0001)
        XCTAssertEqual(QualityBand.opacity(age: 7 * 86400), QualityBand.minOpacity)
        XCTAssertEqual(QualityBand.opacity(age: 10 * 86400), QualityBand.minOpacity, "an old result stays visible")
        XCTAssertEqual(QualityBand.opacity(age: -3600), 0, "nothing before the sample")
    }

    func testEachSampleRunsUntilTheNextOne() {
        let samples = [CitySample(value: "130", date: "2026-12-14", over: true), CitySample(value: "<10", date: "2026-12-07", over: false)]
        let until = Date(timeIntervalSince1970: 1_798_000_000)
        let bands = QualityBand.bands(samples, until: until)
        XCTAssertEqual(bands.map(\.over), [false, true], "oldest first")
        XCTAssertEqual(bands[0].end, bands[1].start)
        XCTAssertEqual(bands[1].end, until)
        // Sample days start at midnight in San Francisco.
        var cal = Calendar(identifier: .gregorian); cal.timeZone = sfTimeZone
        XCTAssertEqual(cal.dateComponents([.year, .month, .day, .hour], from: bands[0].start), DateComponents(year: 2026, month: 12, day: 7, hour: 0))
    }
}
