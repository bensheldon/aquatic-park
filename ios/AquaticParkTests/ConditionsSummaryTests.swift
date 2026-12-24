import SwiftUI
import XCTest
@testable import AquaticPark

/// The summary under the webcam (ios/BEHAVIOR.md, "Webcam").
final class ConditionsSummaryTests: XCTestCase {
    private var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = sfTimeZone; return c }()
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func inputs() -> ConditionsSummary.Inputs {
        var d = ConditionsSummary.Inputs()
        d.current = [Point(t: at(19, 9), v: 0.5), Point(t: at(19, 11), v: 2.5), Point(t: at(19, 12, 35), v: 3.1), Point(t: at(19, 15), v: 0)]
        d.currentEvents = [Event(t: at(19, 12, 35), type: "flood", v: 3.1), Event(t: at(19, 15), type: "slack", v: 0), Event(t: at(19, 17, 55), type: "ebb", v: -3.0)]
        d.hours = [HourForecast(t: at(19, 11), temp: 56, wind: "W 2", sky: "Clear")]
        d.rainPct = [Point(t: at(19, 11), v: 0), Point(t: at(20, 2), v: 60), Point(t: at(20, 4), v: 10)]
        d.windMph = [Point(t: at(19, 11), v: 2.3), Point(t: at(19, 16), v: 12.7)]
        d.tempF = [Point(t: at(19, 0), v: 56), Point(t: at(20, 0), v: 56)]
        d.waterTempHistory = [Point(t: at(19, 0), v: 58.5), Point(t: at(19, 10), v: 58.5)]
        d.citySamples = [CitySample(value: "10", date: "2026-12-14", over: false)]
        d.airQuality = [Point(t: at(19, 0), v: 56), Point(t: at(20, 0), v: 56)]
        d.cityStatus = "safe"; d.cityStatusDate = "2026-12-19"
        d.fahrenheit = true
        return d
    }

    /// The text with non-breaking spaces as plain spaces, so the expected text is easy to read.
    private func plain(_ s: String?) -> String? { s?.replacingOccurrences(of: "\u{00A0}", with: " ") }
    private func plain(_ s: String) -> String { s.replacingOccurrences(of: "\u{00A0}", with: " ") }

    func testNumbersStayWithTheirUnits() {
        let text = ConditionsSummary(inputs(), at: at(19, 11)).paragraphs.joined(separator: " ")
        for unit in ["kt", "pm", "am", "MPN", "days"] {
            XCTAssertNil(text.range(of: "[0-9] \(unit)\\b", options: .regularExpression), "a plain space before \(unit)")
            XCTAssertNotNil(text.range(of: "[0-9]\u{00A0}\(unit)\\b", options: .regularExpression), "a non-breaking space before \(unit)")
        }
        XCTAssertTrue(text.contains("AQI\u{00A0}56"), "AQI stays with its number")
    }

    func testDescribesNowAndWhatChangesNext() {
        let s = ConditionsSummary(inputs(), at: at(19, 11))
        XCTAssertEqual(s.paragraphs.map(plain), [
            "Current is flooding at 2.5 kt, building to max flood of 3.1 kt at 12:35 pm. Next slack is at 3:00 pm.",
            "Water temperature is 58.5°F. Air temperature is 56°F.",
            "Wind is 2 kt out of the W → until 4:00 pm, when it will build to 11 kt.",
            "Weather is clear, with rain expected tomorrow at 2:00 am through 4:00 am.",
            "Water quality is good at 10 MPN, tested 5 days ago by SFPUC. Air quality is moderate at AQI 56.",
        ])
    }

    func testAfterThePeakTheCurrentDiesToSlack() {
        XCTAssertEqual(plain(ConditionsSummary.currentText(inputs(), at(19, 13))), "Current is flooding at 2.6 kt, dying to slack at 3:00 pm. Next max ebb is 3.0 kt at 5:55 pm.")
    }

    func testTemperaturesInCelsiusWhenThePhoneIsMetric() {
        var d = inputs()
        d.fahrenheit = false
        XCTAssertEqual(ConditionsSummary.waterTempText(d, at(19, 9)), "Water temperature is 14.7°C.")
        XCTAssertEqual(ConditionsSummary.airTempText(d, at(19, 11)), "Air temperature is 13°C.")
    }

    func testTheUnitToggleSavesOnlyAChoiceThatDiffersFromThePhone() {
        // A US phone: the first tap saves °C, the next goes back to following the phone.
        XCTAssertEqual(ConditionsSummary.toggledUnit(saved: nil, system: true), false)
        XCTAssertNil(ConditionsSummary.toggledUnit(saved: false, system: true))
        // A metric phone: the first tap saves °F.
        XCTAssertEqual(ConditionsSummary.toggledUnit(saved: nil, system: false), true)
        XCTAssertNil(ConditionsSummary.toggledUnit(saved: true, system: false))
    }

    @MainActor func testTheTabBarLabelsUseTheUnitTheyAreGiven() {
        let store = DashboardStore()
        store.waterTempF = 59
        store.hours = [HourForecast(t: at(19, 10), temp: 50, wind: "W 7", sky: "Sunny")]
        let f = TabPreview(store: store, now: at(19, 11), fahrenheit: true), c = TabPreview(store: store, now: at(19, 11), fahrenheit: false)
        XCTAssertEqual(f.water, "59°F")
        XCTAssertEqual(c.water, "15°C")
        XCTAssertEqual(f.weather, "50°F · 7 kt →")
        XCTAssertEqual(c.weather, "10°C · 7 kt →")
        XCTAssertEqual(f.conditions, "59°F · 7 kt", "the water and weather tab: water temperature and wind")
        XCTAssertEqual(c.conditions, "15°C · 7 kt")
    }

    func testWaterTemperatureStopsThreeHoursAfterTheDataEnds() {
        XCTAssertNil(ConditionsSummary.waterTempText(inputs(), at(19, 18)), "more than 3 hours after the data ends")
    }

    func testRainLooksThroughTheWholeForecast() {
        var d = inputs()
        d.rainPct = [Point(t: at(19, 11), v: 0), Point(t: at(21, 14), v: 70), Point(t: at(21, 18), v: 10)]
        XCTAssertEqual(plain(ConditionsSummary.skyText(d, at(19, 11))), "Weather is clear, with rain expected Monday at 2:00 pm through 6:00 pm.")
        d.rainPct = [Point(t: at(19, 11), v: 0), Point(t: at(20, 14), v: 70), Point(t: at(21, 10), v: 10)]
        XCTAssertEqual(plain(ConditionsSummary.skyText(d, at(19, 11))), "Weather is clear, with rain expected tomorrow at 2:00 pm through Monday at 10:00 am.", "an end on another day says its day")
        d.rainPct = [Point(t: at(19, 11), v: 0), Point(t: at(22, 18), v: 10)]
        XCTAssertEqual(plain(ConditionsSummary.skyText(d, at(19, 11))), "Weather is clear, with no rain expected through Tuesday.")
    }

    func testABelowLimitSampleSaysUnder() {
        var d = inputs()
        d.citySamples = [CitySample(value: "<10", date: "2026-12-14", over: false)]
        XCTAssertEqual(plain(ConditionsSummary.qualityText(d, at(19, 11))), "Water quality is good at under 10 MPN, tested 5 days ago by SFPUC.")
    }

    func testABeachWarningComesFirstAndTheSummaryNeverSaysGood() {
        for (status, name) in [("posted", ": Unsafe, ‘No Swimming’ signs posted"), ("discharge", ": Unsafe, sewage discharge"), ("closed", ": Closed"), ("something new", "")] {
            var d = inputs()
            d.cityStatus = status; d.cityStatusDate = "2026-12-19"
            d.airQuality = [Point(t: at(19, 0), v: 40), Point(t: at(20, 23), v: 40)]
            let s = ConditionsSummary(d, at: at(19, 11)).paragraphs.map(plain)
            XCTAssertEqual(s.first, "Beach warning\(name), as of today.")
            XCTAssertEqual(s.last, "Water quality is 10 MPN, tested 5 days ago by SFPUC. Air quality is AQI 40.")
            XCTAssertFalse(s.joined().lowercased().contains("good"))
            XCTAssertEqual(plain(ConditionsSummary.warningText(d, at(20, 11))), "Beach warning\(name), as of 1 day ago.")
        }
    }

    func testTemperaturesSayForecastOnlyForTimesAhead() {
        var d = inputs()
        d.ahead = true
        XCTAssertEqual(ConditionsSummary(d, at: at(19, 11)).paragraphs[1], "Forecast water temperature is 58.5°F. Forecast air temperature is 56°F.")
        XCTAssertFalse(ConditionsSummary(inputs(), at: at(19, 11)).paragraphs.joined().contains("orecast"))
    }

    func testForecastTemperaturesKeepTheirColors() {
        let a = SummaryStyle.styled("Forecast water temperature is 58.5°F. Forecast air temperature is 56°F.")
        func text(_ c: Color) -> [String] { a.runs.filter { $0.foregroundColor == c }.map { String(a[$0.range].characters) } }
        XCTAssertEqual(text(Palette.waterTemp), ["58.5°F"])
        XCTAssertEqual(text(Palette.tempLabel), ["56°F"])
    }

    func testAPoorSampleStaysPoorDuringABeachWarning() {
        var d = inputs()
        d.cityStatus = "posted"; d.cityStatusDate = "2026-12-19"
        d.citySamples = [CitySample(value: "200", date: "2026-12-18", over: true)]
        XCTAssertEqual(plain(ConditionsSummary.qualityText(d, at(19, 11))), "Water quality is poor at 200 MPN, tested 1 day ago by SFPUC.")
    }

    func testNoBeachWarningWhenTheStatusIsSafe() {
        var d = inputs()
        d.cityStatus = "safe"; d.cityStatusDate = "2026-12-19"
        XCTAssertNil(ConditionsSummary.warningText(d, at(19, 11)))
        XCTAssertEqual(plain(ConditionsSummary.qualityText(d, at(19, 11))), "Water quality is good at 10 MPN, tested 5 days ago by SFPUC.")
    }

    func testTemperaturesMakeNoClaimAboutTheirSource() {
        for hour in [1, 9, 11] {
            let text = [ConditionsSummary.waterTempText(inputs(), at(19, hour)), ConditionsSummary.airTempText(inputs(), at(19, hour))].compactMap { $0 }
            XCTAssertEqual(text, ["Water temperature is 58.5°F.", "Air temperature is 56°F."])
        }
    }

    func testSummaryHighlightsRainButNotItsEndTime() {
        func highlighted(_ text: String) -> [String] {
            let a = SummaryStyle.styled(text)
            return a.runs.filter { $0.foregroundColor == Palette.rainLabel }.map { String(a[$0.range].characters) }
        }
        XCTAssertEqual(highlighted("Weather is light rain, with rain until 4:00\u{00A0}pm."), ["rain"])
        XCTAssertEqual(highlighted("Weather is cloudy, with rain expected tomorrow at 2:00\u{00A0}pm."), ["rain expected tomorrow"])
    }

    func testTheWeatherSaysTheCloudCover() {
        var d = inputs()
        d.skyCover = [Point(t: at(19, 0), v: 55), Point(t: at(20, 0), v: 55)]
        XCTAssertEqual(ConditionsSummary(d, at: at(19, 11)).paragraphs.map(plain)[3],
                       "Weather is clear, with rain expected tomorrow at 2:00 am through 4:00 am. Cloud cover is 55%.")
    }

    func testLeavesOutWhatTheDataDoesNotCover() {
        XCTAssertEqual(ConditionsSummary(.init(), at: at(19, 11)).paragraphs, [])
    }
}
