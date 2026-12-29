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

    private func surfrider(_ value: Double?, _ date: String = "2026-12-26", stale: Bool = false) -> SurfriderSample {
        SurfriderSample(value: value, date: date, over: (value ?? 0) > 104, caution: false, stale: stale)
    }

    private func city(_ value: String, _ date: String = "2026-12-26", over: Bool = false) -> CitySample {
        CitySample(value: value, date: date, over: over)
    }

    private func shown(_ city: [CitySample], _ surfrider: SurfriderSample?, at time: String = "2026-12-29 10:00") -> QualityBand.Shown? {
        QualityBand.shown(city: city, surfrider: surfrider, at: sfTime(time))
    }

    func testOnTheSameDayTheHigherResultShows() {
        // The real results of December 26, 2026.
        XCTAssertEqual(shown([city("20")], surfrider(384)), .surfrider(surfrider(384)))
        XCTAssertEqual(shown([city("200", over: true)], surfrider(20)), .city(city("200", over: true)))
        XCTAssertEqual(shown([city(">24196", over: true)], surfrider(384)), .city(city(">24196", over: true)))
        XCTAssertEqual(shown([city("20.5")], surfrider(100)), .surfrider(surfrider(100)))
    }

    func testOnTheSameDayEqualResultsShowTheCitys() {
        XCTAssertEqual(shown([city("20")], surfrider(20)), .city(city("20")))
        XCTAssertEqual(shown([city("<10")], surfrider(10)), .city(city("<10")))
        XCTAssertEqual(shown([city("<10")], surfrider(11)), .surfrider(surfrider(11)))
    }

    func testOnDifferentDaysTheNewerSampleShowsWhateverItsResult() {
        XCTAssertEqual(shown([city("20", "2026-12-27")], surfrider(384)), .city(city("20", "2026-12-27")))
        XCTAssertEqual(shown([city("200", "2026-12-25", over: true)], surfrider(20)), .surfrider(surfrider(20)))
    }

    func testWithOneSourceItsSampleShows() {
        XCTAssertEqual(shown([city("20")], nil), .city(city("20")))
        XCTAssertEqual(shown([city("20")], surfrider(nil)), .city(city("20")))
        XCTAssertEqual(shown([], surfrider(384)), .surfrider(surfrider(384)))
        XCTAssertNil(shown([], nil))
    }

    func testAStaleSurfriderSampleShowsOnlyWhenItIsNewer() {
        XCTAssertEqual(shown([city("20")], surfrider(384, stale: true)), .city(city("20")))
        XCTAssertEqual(shown([city("20", "2026-12-25")], surfrider(384, stale: true)), .surfrider(surfrider(384, stale: true)))
    }

    func testLookingBackAndAheadUsesTheSamplesTakenByThen() {
        let samples = [city("20"), city("31", "2026-12-19")]
        XCTAssertEqual(shown(samples, surfrider(384), at: "2026-12-25 23:00"), .city(city("31", "2026-12-19")))
        XCTAssertEqual(shown(samples, surfrider(384), at: "2026-12-26 00:00"), .surfrider(surfrider(384)))
        XCTAssertEqual(shown(samples, surfrider(384), at: "2026-12-31 10:00"), .surfrider(surfrider(384)))
    }
}
