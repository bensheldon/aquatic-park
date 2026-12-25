import SwiftUI
import XCTest
@testable import AquaticPark

/// The city's beach status: its wording, its age, and when a sample may be called good
/// (ios/BEHAVIOR.md, "Words").
final class BeachStatusTests: XCTestCase {
    private let now = ISO8601DateFormatter().date(from: "2026-12-24T20:00:00Z")!
    private func status(_ s: String?, _ date: String? = "2026-12-24", at time: Date? = nil) -> BeachStatus {
        BeachStatus(status: s, date: date, at: time ?? now, now: now)
    }
    private func plain(_ s: String?) -> String? { s?.replacingOccurrences(of: "\u{00A0}", with: " ") }
    private func feeds(_ s: String?, _ date: String?, sample: Bool = true) -> ParsedFeeds {
        var f = ParsedFeeds()
        f.cityStatus = s; f.cityStatusDate = date
        if sample { f.citySamples = [CitySample(value: "52", date: "2026-12-21", over: false)] }
        return f
    }

    func testTheWordingOfEachStatus() {
        let expected = [
            ("posted", "Beach warning: Unsafe, ‘No Swimming’ signs posted, as of today", "Unsafe: ‘No Swimming’ signs, as of today", "Unsafe · today"),
            ("discharge", "Beach warning: Unsafe, sewage discharge, as of today", "Unsafe: sewage discharge, as of today", "Unsafe · today"),
            ("closed", "Beach warning: Closed, as of today", "Closed, as of today", "Closed · today"),
            ("something new", "Beach warning, as of today", "Warning, as of today", "Warning · today"),
        ]
        for (s, sentence, list, short) in expected {
            let b = status(s)
            XCTAssertEqual([b.sentence, b.listText, b.shortText()], [sentence, list, short])
            XCTAssertFalse(b.safe, s)
        }
        XCTAssertEqual(BeachWarning.allCases.map(\.color), [Palette.amber, Palette.red, Palette.red, Palette.amber])
    }

    func testOnlyUnsafeHasTheWaterQualitysIcon() {
        XCTAssertEqual(BeachWarning.allCases.map(\.symbol), [QualitySymbol.water, QualitySymbol.water, nil, nil], "posted, discharge, closed, other")
    }

    func testTheWarningsAgeAlwaysShows() {
        XCTAssertEqual(plain(status("posted", "2026-12-23").sentence), "Beach warning: Unsafe, ‘No Swimming’ signs posted, as of 1 day ago")
        XCTAssertEqual(plain(status("posted", "2026-12-22").sentence), "Beach warning: Unsafe, ‘No Swimming’ signs posted, as of 2 days ago")
        XCTAssertEqual(status("closed", "2026-12-22").shortText(), "Closed · 2d ago")
        XCTAssertEqual(status("discharge", at: now + 5 * 86400).shortText(), "Unsafe · today", "for a time ahead, it counts from now")
        XCTAssertEqual(status("posted", nil).sentence, "Beach warning: Unsafe, ‘No Swimming’ signs posted", "no date, no age")
    }

    func testOnlyARecentSafeStatusIsSafe() {
        XCTAssertTrue(status("safe").safe)
        XCTAssertTrue(status(" Safe ", "2026-12-23").safe, "yesterday's, until the city posts today's")
        XCTAssertFalse(status("safe", "2026-12-22").safe, "old")
        XCTAssertFalse(status("safe", nil).safe, "of an unknown age")
        XCTAssertTrue(status("safe", at: now + 5 * 86400).safe, "a swim ahead")
        XCTAssertTrue(status("safe", at: now - 2 * 86400).safe, "looking back")
        for s in [nil, "", "unknown", "Not sampled"] { XCTAssertEqual(status(s), BeachStatus(days: 0), "no warning and no verdict") }
    }

    @MainActor func testWithoutARecentSafeStatusNothingSaysGoodOrIsGreen() {
        for (s, date) in [(nil, nil), ("safe", "2026-12-20"), ("unknown", "2026-12-24")] as [(String?, String?)] {
            let g = Glance(at: now, feeds: feeds(s, date))
            XCTAssertNil(g.warning)
            XCTAssertEqual(g.qualityText, "52 MPN · 3d")
            XCTAssertEqual(g.qualityColor, Palette.primary)
            XCTAssertEqual(g.qualitySpoken, "Water quality 52 MPN")
            XCTAssertEqual(g.scheduleText(now: now, fahrenheit: true), "52 MPN, 3d ago")
            XCTAssertEqual(WaterAir(g).water, .init(text: "52", color: Palette.primary, age: "3d ago"))
            XCTAssertEqual(g.watchRows(ahead: false, fahrenheit: true)[1], WatchRow(label: "Quality", value: "52 MPN · 3d", dot: Palette.primary, symbol: QualitySymbol.water))
            var d = ConditionsSummary.Inputs(citySamples: feeds(nil, nil).citySamples ?? [])
            d.cityStatus = s; d.cityStatusDate = date
            XCTAssertEqual(ConditionsSummary(d, at: now).paragraphs.map(plain), ["Water quality is 52 MPN, tested 3 days ago by SFPUC."])
            XCTAssertEqual(WaterQuality(beach: g.beach, city: g.quality, surfrider: nil), .unknown)
        }
        XCTAssertEqual(Glance(at: now, feeds: feeds("safe", "2026-12-24")).qualityColor, Palette.green)
    }

    @MainActor func testAWarningShowsWithoutASample() {
        for s in ["posted", "discharge", "closed", "something new"] {
            let g = Glance(at: now, feeds: feeds(s, "2026-12-24", sample: false))
            let short = g.beach.shortText()
            XCTAssertNotNil(short)
            XCTAssertNil(g.quality)
            XCTAssertEqual(g.inlineTexts, [g.beach.shortText(separator: ", ")])
            XCTAssertEqual(g.scheduleText(now: now, fahrenheit: true), g.beach.listText)
            XCTAssertEqual(g.watchRows(ahead: false, fahrenheit: true)[1].value, short)
            XCTAssertEqual(WaterAir(g).water.age, "today")
            XCTAssertTrue(WaterAir(g).water.bad)
            XCTAssertEqual(ConditionsSummary(.init(cityStatus: s, cityStatusDate: "2026-12-24"), at: now).paragraphs, [g.beach.sentence! + "."])
        }
    }

    func testTheSummarysWarningIsInItsStatussColor() {
        for w in BeachWarning.allCases {
            let a = SummaryStyle.styled(BeachStatus(warning: w, days: 2).sentence! + ".")
            XCTAssertEqual(a.runs.filter { $0.foregroundColor == w.color }.map { String(a[$0.range].characters) }, [w.sentence])
        }
    }
}
