import SwiftUI
import XCTest
@testable import AquaticPark

/// The wind's gusts on the Live tab, in the list of values and on the weather chart.
final class WindGustTests: XCTestCase {
    private var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = sfTimeZone; return c }()
    /// A time in December 2026. The 17th is a Thursday.
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    /// Hourly speeds in knots, from noon on the 17th.
    private func hourly(_ knots: [Double]) -> [Point] {
        knots.enumerated().map { Point(t: at(17, 12) + Double($0.offset) * 3600, v: $0.element / 0.868976) }
    }
    private func sentence(wind: [Double], gusts: [Double], from: String? = "WNW", at time: Date) -> String? {
        var d = ConditionsSummary.Inputs()
        d.windMph = hourly(wind); d.gustMph = hourly(gusts)
        if let from { d.hours = [HourForecast(t: at(17, 12), temp: 60, wind: "\(from) 13", sky: "Sunny")] }
        return ConditionsSummary.windText(d, time)?.replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    func testTheSentenceSaysTheGustsBeforeTheChange() {
        XCTAssertEqual(sentence(wind: [13, 13, 7], gusts: [18, 18, 12], at: at(17, 12)),
                       "Wind is 13 kt out of the WNW ↘, gusting to 18 kt, until 2:00 pm, when it will ease to 7 kt.")
        XCTAssertEqual(sentence(wind: [13, 13], gusts: [18, 18], at: at(17, 12)), "Wind is 13 kt out of the WNW ↘, gusting to 18 kt, for the next day.")
        XCTAssertEqual(sentence(wind: [13, 13], gusts: [18, 18], from: nil, at: at(17, 12)), "Wind is 13 kt, gusting to 18 kt, for the next day.")
    }

    func testTheSentenceIsTheSameAsBeforeWithoutGusts() {
        for gusts in [[], [17, 17]] as [[Double]] {
            XCTAssertEqual(sentence(wind: [13, 13], gusts: gusts, at: at(17, 12)), "Wind is 13 kt out of the WNW ↘ for the next day.")
        }
    }

    func testTheSentencesGustHasTheWindsColor() {
        let nb = "\u{00A0}"
        let text = SummaryStyle.styled("Wind is 13\(nb)kt out of the WNW\(nb)↘, gusting to 18\(nb)kt, for the next day.")
        let colored = text.runs.filter { $0.foregroundColor == Palette.wind }.map { String(text[$0.range].characters) }
        XCTAssertEqual(colored, ["13\(nb)kt out of the WNW\(nb)↘", "18\(nb)kt"])
    }

    func testGustsShowFrom5KnotsAboveTheWindAsBothAreShown() {
        func gust(_ wind: Double, _ gust: Double) -> Int? { WindGust.knots(hourly([gust]), wind: hourly([wind]), at: at(17, 12)) }
        XCTAssertEqual(gust(13, 18), 18)
        XCTAssertNil(gust(13, 17))
        XCTAssertEqual(gust(13.4, 17.6), 18, "4.2 kt apart, shown as 13 and 18")
        XCTAssertNil(gust(12.6, 17.4), "4.8 kt apart, shown as 13 and 17")
    }

    func testGustsFollowTheSelectedTime() {
        let wind = hourly([10, 10, 10]), gusts = hourly([12, 20, 12])
        XCTAssertNil(WindGust.knots(gusts, wind: wind, at: at(17, 12)))
        XCTAssertEqual(WindGust.knots(gusts, wind: wind, at: at(17, 12, 45)), 18)
        XCTAssertEqual(WindGust.knots(gusts, wind: wind, at: at(17, 13)), 20)
        XCTAssertNil(WindGust.knots(gusts, wind: wind, at: at(17, 14)))
    }

    func testGustsAreNotMadeUpWhereTheDataIsMissing() {
        let wind = hourly([10, 10, 10, 10, 10]), gusts = hourly([20, 20, 20, 20, 20])
        XCTAssertNil(WindGust.knots(gusts, wind: wind, at: at(17, 11)), "before the data")
        XCTAssertNil(WindGust.knots(gusts, wind: wind, at: at(17, 17)), "after it")
        let gap = [gusts[0], gusts[1], gusts[3], gusts[4]]
        XCTAssertNil(WindGust.knots(gap, wind: wind, at: at(17, 13, 30)), "in a gap")
        XCTAssertEqual(WindGust.bands(gap, wind: wind).map { $0.map(\.t) }, [[at(17, 12), at(17, 13)], [at(17, 15), at(17, 16)]], "the chart leaves the gap open")
    }

    func testTheChartsBandGoesFromTheWindToTheGustEveryHourHoweverSmall() {
        let wind = hourly([10, 10, 10]), gusts = hourly([11, 20, 9])
        let band = WindGust.bands(gusts, wind: wind)
        XCTAssertEqual(band.count, 1)
        XCTAssertEqual(band[0].map(\.wind), wind.map(\.v))
        XCTAssertEqual(band[0].map(\.gust), [gusts[0].v, gusts[1].v, wind[2].v], "never below the wind")
        XCTAssertEqual(WindGust.bands([], wind: wind), [])
    }

    func testTheChartsScaleReachesTheHighestGustAndIsTheSameAsBeforeWithoutAny() {
        let wind = [Point(t: at(17, 12), v: 20), Point(t: at(17, 13), v: 10)]
        XCTAssertEqual(WindGust.chartTop(wind: wind, gusts: []), 23, accuracy: 0.001)
        XCTAssertEqual(WindGust.chartTop(wind: wind, gusts: [Point(t: at(17, 13), v: 40)]), 46, accuracy: 0.001)
        XCTAssertEqual(WindGust.chartTop(wind: [], gusts: []), 15)
    }

    func testReadsTheGustsFromTheAPI() throws {
        let time = #"{"t":"2026-12-17T20:00:00Z","v":"#
        XCTAssertEqual(try ParsedFeeds(api: Data(#"{"weather":{"windMph":[\#(time)15}],"windGustMph":[\#(time)20.7}]}}"#.utf8)).gustMph, [Point(t: at(17, 12), v: 20.7)])
        XCTAssertEqual(try ParsedFeeds(api: Data(#"{"weather":{"windMph":[\#(time)15}]}}"#.utf8)).gustMph, [], "none with a new wind, which clears the last ones")
        XCTAssertNil(try ParsedFeeds(api: Data("{}".utf8)).gustMph, "unknown, which keeps the last ones")
    }

    func testDayFilesAddTheirGusts() {
        var latest = ParsedFeeds(), day = ParsedFeeds()
        latest.gustMph = Array(hourly([18, 19]))
        day.gustMph = hourly([0, 0, 20])
        XCTAssertEqual(DayFeed.extend(latest, with: ["2026-12-18": day]).gustMph, hourly([18, 19, 20]))
    }
}
