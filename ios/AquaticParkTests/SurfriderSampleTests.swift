import SwiftUI
import XCTest
@testable import AquaticPark

/// Surfrider's water quality sample in the summary, the widgets, the watch and the Schedule tab. The data
/// is read from the API's JSON, as each of them does.
@MainActor final class SurfriderSampleTests: XCTestCase {
    private let now = sfTime("2026-12-29 10:00")

    /// The city's 20 MPN of December 26, 2026, with a Surfrider sample.
    private func feeds(_ value: Double?, status: String? = "safe", date: String = "2026-12-26", stale: Bool = false) -> ParsedFeeds {
        let city: [String: Any] = ["value": "20", "date": "2026-12-26", "over": false]
        var quality: [String: Any] = ["citySample": city, "citySamples": [city]]
        if let status { quality["cityStatus"] = ["status": status, "date": "2026-12-29"] }
        if let value { quality["surfrider"] = ["value": value, "date": date, "over": value > 104, "caution": (36...104).contains(value), "stale": stale] }
        return try! ParsedFeeds(api: JSONSerialization.data(withJSONObject: ["version": 1, "quality": quality]))
    }

    private func glance(_ f: ParsedFeeds) -> Glance { Glance(at: now, feeds: f) }
    private func schedule(_ f: ParsedFeeds) -> SchedulePart? { glance(f).scheduleParts(now: now, fahrenheit: true).first }
    private func watchRow(_ f: ParsedFeeds) -> WatchRow { glance(f).watchRows(ahead: false, fahrenheit: true)[1] }
    private func summary(_ f: ParsedFeeds) -> String {
        let store = DashboardStore()
        store.citySamples = f.citySamples ?? []; store.surfrider = f.surfrider
        store.cityStatus = f.cityStatus; store.cityStatusDate = f.cityStatusDate
        return ConditionsSummary(.init(store), at: now).paragraphs.joined(separator: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    /// What each place says about the water, VoiceOver included.
    private func everything(_ f: ParsedFeeds) -> String {
        let g = glance(f), part = schedule(f)
        return [summary(f), part?.text, part?.spoken, g.qualityText, g.qualitySpoken, WaterAir(g).water.line, WaterAir.spoken(g), watchRow(f).value]
            .compactMap { $0 }.joined(separator: "\n")
    }

    func testAFailingSampleFromTheSameDayShowsInTheSummary() {
        let poor = "Water quality is poor at 384 MPN, tested 3 days ago by Surfrider."
        XCTAssertEqual(summary(feeds(384)), poor)
        XCTAssertEqual(summary(feeds(384, status: nil)), poor)
        XCTAssertEqual(summary(feeds(384, status: "posted")), "Beach warning: Unsafe, ‘No Swimming’ signs posted, as of today. \(poor)")
    }

    func testAFailingSampleFromTheSameDayIsPoorInTheSchedule() {
        for status in ["safe", nil] {
            XCTAssertEqual(schedule(feeds(384, status: status))?.text, "Poor")
            XCTAssertEqual(schedule(feeds(384, status: status))?.color, Palette.red)
            XCTAssertEqual(schedule(feeds(384, status: status))?.spoken, "Water quality 384 MPN, poor")
        }
        XCTAssertEqual(schedule(feeds(384, status: "posted"))?.text, "Unsafe: ‘No Swimming’ signs, as of today")
    }

    func testAFailingSampleFromTheSameDayIsRedInTheWidgets() {
        for status in ["safe", nil] {
            let g = glance(feeds(384, status: status))
            XCTAssertEqual(g.qualityText, "384 MPN · 3d")
            XCTAssertEqual(g.qualityColor, Palette.red)
            XCTAssertEqual(g.qualitySpoken, "Water quality 384 MPN, poor")
        }
        XCTAssertEqual(glance(feeds(384, status: "posted")).qualityColor, Palette.amber)
        XCTAssertNil(glance(feeds(384, status: "posted")).qualitySpoken)
    }

    func testAFailingSampleFromTheSameDayFillsTheComplicationAndIsRedOnTheLockScreen() {
        for status in ["safe", nil] {
            let g = glance(feeds(384, status: status))
            XCTAssertEqual(WaterAir(g).water, .init(text: "384", color: Palette.red, bad: true, age: "3d ago"))
            XCTAssertTrue(WaterAir.spoken(g).hasPrefix("Water quality 384 MPN, poor, sampled 3 days ago"))
        }
        XCTAssertEqual(WaterAir(glance(feeds(384, status: "posted"))).water, .init(text: "Unsafe", color: Palette.amber, bad: true, warning: true, age: "today"))
    }

    func testAFailingSampleFromTheSameDayIsRedInTheWatchApp() {
        for status in ["safe", nil] {
            XCTAssertEqual(watchRow(feeds(384, status: status)), WatchRow(label: "Quality", value: "384 MPN · 3d", dot: Palette.red, symbol: QualitySymbol.water))
        }
        XCTAssertEqual(watchRow(feeds(384, status: "posted")).label, "Beach")
    }

    func testACautionSampleIsAmberAndNeverGood() {
        for status in ["safe", nil] {
            let f = feeds(40, status: status), g = glance(f)
            XCTAssertEqual(summary(f), "Water quality is 40 MPN, tested 3 days ago by Surfrider.")
            XCTAssertEqual(schedule(f)?.text, "40 MPN, 3d ago")
            XCTAssertEqual(schedule(f)?.color, Palette.amber)
            XCTAssertEqual(g.qualityColor, Palette.amber)
            XCTAssertEqual(g.qualitySpoken, "Water quality 40 MPN")
            XCTAssertEqual(WaterAir(g).water, .init(text: "40", color: Palette.amber, age: "3d ago"))
            XCTAssertEqual(watchRow(f).dot, Palette.amber)
            XCTAssertFalse(everything(f).lowercased().contains("good"))
        }
        XCTAssertEqual(summary(feeds(40, status: "posted")), "Beach warning: Unsafe, ‘No Swimming’ signs posted, as of today. Water quality is 40 MPN, tested 3 days ago by Surfrider.")
    }

    func testACautionSamplesNumberIsAmberInTheSummary() {
        let a = SummaryStyle.styled("Water quality is 40\u{00A0}MPN, tested 3\u{00A0}days ago by Surfrider.", caution: true)
        XCTAssertEqual(a.runs.filter { $0.foregroundColor == Palette.amber }.map { String(a[$0.range].characters) }, ["40\u{00A0}MPN"])
    }

    func testAPassingSampleIsGoodOnlyWhileTheCitySaysTheBeachIsSafe() {
        let safe = feeds(30), unknown = feeds(30, status: nil)
        XCTAssertEqual(summary(safe), "Water quality is good at 30 MPN, tested 3 days ago by Surfrider.")
        XCTAssertEqual(schedule(safe)?.text, "Good")
        XCTAssertEqual(glance(safe).qualitySpoken, "Water quality 30 MPN, good")
        XCTAssertEqual(glance(safe).qualityColor, Palette.green)
        XCTAssertEqual(summary(unknown), "Water quality is 30 MPN, tested 3 days ago by Surfrider.")
        XCTAssertEqual(schedule(unknown)?.text, "30 MPN, 3d ago")
        XCTAssertFalse(everything(unknown).lowercased().contains("good"))
    }

    func testAStaleSampleIsNeverGood() {
        for value in [20.0, 40, 384] {
            let f = feeds(value, date: "2026-12-27", stale: true)
            XCTAssertEqual(glance(f).qualityText, "\(Int(value)) MPN · 2d")
            XCTAssertEqual(glance(f).qualityColor, Palette.secondary, "gray, as on the Weather and water tab")
            XCTAssertFalse(everything(f).lowercased().contains("good"))
        }
    }

    func testASavedCopyWithoutASurfriderSampleShowsTheCitys() {
        XCTAssertEqual(summary(feeds(nil)), "Water quality is good at 20 MPN, tested 3 days ago by SFPUC.")
        XCTAssertEqual(schedule(feeds(nil))?.text, "Good")
        XCTAssertEqual(WaterAir(glance(feeds(nil))).water, .init(text: "20", color: Palette.green, age: "3d ago"))
        XCTAssertEqual(watchRow(feeds(nil)).value, "20 MPN · 3d")
    }

    func testTheSampleReachesSchedulesThroughTheStoreAndDayFiles() {
        let store = DashboardStore()
        store.surfrider = feeds(384).surfrider
        XCTAssertEqual(store.feeds.surfrider?.value, 384)
        let swim = sfTime("2027-01-05 08:00")
        var latest = feeds(384); latest.current = [Point(t: now, v: 1)]
        let far = DayFeed.feeds(at: swim, latest: latest, days: [DayFeed.date(of: swim): ParsedFeeds()])
        XCTAssertEqual(Glance(at: swim, feeds: far, now: now).scheduleText(now: now, fahrenheit: true), "Poor")
    }
}
