import XCTest
@testable import AquaticPark

/// What the widgets show (ios/BEHAVIOR.md, "Widgets").
final class GlanceTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ h: Double) -> Date { t0.addingTimeInterval(h * 3600) }

    /// Slack at 0 h, max flood of 2 kt at 3 h, slack at 6 h, with 12 hours of data from 0 h.
    private var feeds: ParsedFeeds {
        var f = ParsedFeeds()
        f.current = stride(from: 0.0, through: 12, by: 0.5).map { Point(t: at($0), v: 2 * sin(.pi * $0 / 6)) }
        f.currentEvents = [Event(t: at(0), type: "slack", v: 0), Event(t: at(3), type: "flood", v: 2),
                           Event(t: at(6), type: "slack", v: 0), Event(t: at(9), type: "ebb", v: -2)]
        f.tideHiLo = [Event(t: at(0), type: "L", v: 1), Event(t: at(6), type: "H", v: 5), Event(t: at(12), type: "L", v: 1)]
        f.tide = Parsers.curveFromHiLo(f.tideHiLo!)
        f.waterTempHistory = [Point(t: at(-2), v: 56), Point(t: at(0), v: 58)]
        f.windMph = [Point(t: at(0), v: 11.5), Point(t: at(12), v: 11.5)]
        return f
    }

    func testTheCurrentAndWhatComesNext() {
        let g = Glance(at: at(1), feeds: feeds)
        XCTAssertEqual(g.direction, 1)
        XCTAssertEqual(g.kind, "Building flood")
        XCTAssertEqual(g.next?.type, "flood")
        XCTAssertEqual(g.speedText, "1.0 kt")
        XCTAssertGreaterThan(g.tilt, 0)

        let ebb = Glance(at: at(8), feeds: feeds)
        XCTAssertEqual(ebb.direction, -1)
        XCTAssertEqual(ebb.kind, "Building ebb")
    }

    func testSlackHasNoDirection() {
        let g = Glance(at: at(6), feeds: feeds)
        XCTAssertEqual(g.kind, "Slack")
        XCTAssertEqual(g.direction, 0)
        XCTAssertEqual(g.tilt, 0)
    }

    func testTheKindIsLowercaseBesideTheSpeed() {
        var g = Glance.sample
        XCTAssertEqual(g.kindAfterSpeed, "building flood")
        g.current = 0; g.kind = "Slack"
        XCTAssertEqual(g.speedText, "0.0 kt"); XCTAssertEqual(g.kindAfterSpeed, "slack")
        XCTAssertEqual(g.speedOrNoData, "0.0 kt")
        g.current = nil
        XCTAssertNil(g.kindAfterSpeed)
        XCTAssertEqual(g.speedOrNoData, "No data")
    }

    func testAtSlackTheNextEventIsThePeakNotTheSameSlack() {
        // Just before the 6 h slack: already 0.0 kt, so "Slack" with "Slack 6:00" under it would repeat itself.
        let g = Glance(at: at(5.99), feeds: feeds)
        XCTAssertEqual(g.kind, "Slack")
        XCTAssertEqual(g.next?.type, "ebb")
    }

    func testAtMaxTheNextEventIsTheSlackNotTheSamePeak() {
        // Just before the 3 h peak of 2 kt: within 5% of it, so "Max flood".
        let g = Glance(at: at(2.9), feeds: feeds)
        XCTAssertEqual(g.kind, "Max flood")
        XCTAssertEqual(g.next?.type, "slack")
    }

    func testTheTideRisesToTheHigh() {
        let g = Glance(at: at(2), feeds: feeds)
        XCTAssertEqual(g.tideRising, true)
        XCTAssertEqual(g.nextTide?.type, "H")
        XCTAssertEqual(Glance(at: at(8), feeds: feeds).tideRising, false)
    }

    func testNothingOutsideTheData() {
        let g = Glance(at: at(13), feeds: feeds)
        XCTAssertNil(g.current)
        XCTAssertNil(g.kind)
        XCTAssertNil(g.tide)
        XCTAssertNil(g.windKt)
        XCTAssertNil(g.speedText)
    }

    func testTheWaterTemperatureStopsThreeHoursAfterTheDataEnds() {
        XCTAssertEqual(Glance(at: at(2.9), feeds: feeds).waterTempF, 58)
        XCTAssertNil(Glance(at: at(3.1), feeds: feeds).waterTempF)
    }

    func testWindInKnotsWithAnArrowForWhereItBlows() {
        var f = feeds
        f.hours = [HourForecast(t: at(0), temp: 60, wind: "NW 10", sky: "Sunny")]
        let g = Glance(at: at(0.5), feeds: f)
        XCTAssertEqual(g.windKt, 10)
        XCTAssertEqual(g.windFrom, "NW")
        XCTAssertEqual(g.windArrow, "↘")
    }

    func testTheTimelineIsEveryQuarterHourForTwelveHoursWhileThereIsData() {
        let now = at(0).addingTimeInterval(7 * 60)
        let dates = Glance.entryDates(from: now, until: at(24))
        XCTAssertEqual(dates.first, now)
        XCTAssertEqual(dates[1].timeIntervalSince(now), 8 * 60, "then on the quarter hour")
        XCTAssertEqual(dates.last, at(12))
        XCTAssertEqual(dates.count, 49)

        XCTAssertEqual(Glance.entryDates(from: now, until: at(1)).last, at(1), "stops where the data ends")
        XCTAssertEqual(Glance.entryDates(from: now, until: nil), [now], "without data, only now")
    }

    func testABeachWarningIsInEffectFromItsDayUntilANewerStatus() {
        func warning(_ status: String?, _ date: String?, at t: String) -> BeachWarning? {
            var f = feeds
            f.cityStatus = status; f.cityStatusDate = date
            return Glance(at: sfTime(t), feeds: f).warning
        }
        XCTAssertEqual(warning("posted", "2026-12-24", at: "2026-12-24 00:01"), .posted)
        XCTAssertEqual(warning("discharge", "2026-12-24", at: "2026-12-26 08:00"), .discharge)
        XCTAssertNil(warning("posted", "2026-12-24", at: "2026-12-23 23:59"), "before the warning's day")
        XCTAssertEqual(warning("posted", nil, at: "2026-12-24 08:00"), .posted, "a warning without a date still shows")
        XCTAssertNil(warning("safe", "2026-12-24", at: "2026-12-24 08:00"))
        XCTAssertNil(warning(nil, nil, at: "2026-12-24 08:00"))
    }

    func testTheLockScreenLineStartsWithTheBeachWarning() {
        var g = Glance(at: sfTime("2026-12-24 12:00"), feeds: ParsedFeeds())
        XCTAssertEqual(g.inlineTexts, ["Aquatic Park"])
        g.warning = .posted
        XCTAssertEqual(g.inlineTexts, ["Unsafe"])
        g.beach.days = 0
        g.current = 1.3; g.next = Event(t: sfTime("2026-12-24 15:40"), type: "slack", v: 0)
        XCTAssertEqual(g.inlineTexts, ["Unsafe, today · 1.3 kt flood · slack 3:40\u{00A0}pm", "Unsafe, today · 1.3 kt flood"])
        g.beach.days = 2
        XCTAssertEqual(g.inlineTexts.last, "Unsafe, 2d ago · 1.3 kt flood")
        g.warning = nil
        XCTAssertEqual(g.inlineTexts, ["1.3 kt flood · slack 3:40\u{00A0}pm"])
    }

    @MainActor func testTheScheduleListSaysForecastAndTheBeachWarning() {
        var f = feeds
        f.hours = [HourForecast(t: at(0), temp: 60, wind: "NW 10", sky: "Sunny")]
        f.citySamples = [CitySample(value: "10", date: "2027-01-10", over: false)]
        f.cityStatus = "safe"; f.cityStatusDate = DayFeed.date(of: at(-5))
        XCTAssertEqual(Glance(at: at(0.5), feeds: f, now: at(-5)).scheduleText(now: at(-5), fahrenheit: true), "Forecast water 58°F · Good · Wind 10 kt NW ↘")
        f.cityStatus = "discharge"
        XCTAssertEqual(Glance(at: at(0.5), feeds: f, now: at(-5)).scheduleText(now: at(-5), fahrenheit: true), "Forecast water 58°F · Unsafe: sewage discharge, as of today · Wind 10 kt NW ↘")
        XCTAssertEqual(Glance(at: at(0.5), feeds: f, now: at(-5)).scheduleText(now: at(0.5), fahrenheit: true), "Water 58°F · Unsafe: sewage discharge, as of today · Wind 10 kt NW ↘")
    }

    /// A missing symbol draws nothing, without an error, so each bundle needs its own copy.
    func testTheQualitySymbolsLoadInTheAppAndEveryExtension() throws {
        XCTAssertNotNil(UIImage(systemName: QualitySymbol.air))
        let app = Bundle.main.bundleURL
        for path in ["", "PlugIns/AquaticParkWidgets.appex", "Watch/AquaticParkWatch.app", "Watch/AquaticParkWatch.app/PlugIns/AquaticParkWatchWidgets.appex"] {
            let bundle = try XCTUnwrap(path.isEmpty ? .main : Bundle(url: app.appending(path: path)), path)
            let image = try XCTUnwrap(UIImage(named: QualitySymbol.water, in: bundle, compatibleWith: nil), path)
            XCTAssertTrue(image.isSymbolImage, path)
        }
    }

    @MainActor func testAirAndWaterQualityHaveTheirIcons() {
        var g = Glance(at: at(0), feeds: ParsedFeeds())
        g.beach.safe = true; g.waterTempF = 58; g.windKt = 12; g.aqi = 63; g.quality = CitySample(value: "<10", date: "2027-01-10", over: false)
        func symbols() -> [String?] { g.scheduleParts(now: at(0), fahrenheit: true).map(\.symbol) }
        XCTAssertEqual(symbols(), [nil, QualitySymbol.water, nil, QualitySymbol.air], "not on the temperature or the wind")
        XCTAssertEqual(g.aqiSpoken, "Air quality index 63, moderate")
        XCTAssertEqual(g.qualitySpoken, "Water quality under 10 MPN, good")
        g.warning = .posted
        XCTAssertEqual(symbols(), [nil, nil, nil, QualitySymbol.air], "the list writes the warning out, without an icon")
        XCTAssertNil(g.qualitySpoken)
    }

    func testABeachWarningReachesSwimsInDayFiles() {
        var latest = feeds
        latest.cityStatus = "posted"; latest.cityStatusDate = DayFeed.date(of: at(0))
        let swim = at(100)
        let f = DayFeed.feeds(at: swim, latest: latest, days: [DayFeed.date(of: swim): ParsedFeeds()])
        XCTAssertEqual(Glance(at: swim, feeds: f, now: at(0)).beach.listText, "Unsafe: ‘No Swimming’ signs, as of today", "the age counts from now, not from the swim")
    }

    func testTheWaterQualitySampleInEffect() {
        var f = feeds
        f.citySamples = [CitySample(value: "31", date: "2027-01-10", over: false), CitySample(value: "200", date: "2027-01-17", over: true)]
        let sf = { (s: String) in ISO8601DateFormatter().date(from: s)! }
        XCTAssertEqual(Glance(at: sf("2027-01-13T20:00:00Z"), feeds: f).qualityText, "31 MPN · 3d")
        XCTAssertEqual(Glance(at: sf("2027-01-17T20:00:00Z"), feeds: f).qualityText, "200 MPN · today")
        XCTAssertNil(Glance(at: sf("2027-01-01T20:00:00Z"), feeds: f).qualityText)
    }
}
