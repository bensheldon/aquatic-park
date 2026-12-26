import XCTest
@testable import AquaticPark

/// Day files for swims beyond v1/latest.json.
final class DayFeedTests: XCTestCase {
    private let cal = Schedule.calendar
    private func sf(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }

    private var latest: ParsedFeeds {
        var f = ParsedFeeds()
        f.current = [Point(t: sf(2026, 12, 21), v: 1), Point(t: sf(2026, 12, 24, 6), v: 1)]
        f.citySamples = [CitySample(value: "10", date: "2026-12-20", over: false)]
        return f
    }

    func testOnlyTheDaysOfSwimsPastLatestAreFetched() {
        let starts = [sf(2026, 12, 22, 16), sf(2026, 12, 24, 16), sf(2026, 12, 24, 18), sf(2026, 12, 26, 8)]
        XCTAssertEqual(DayFeed.needed(for: starts, latest: latest), ["2026-12-24", "2026-12-26"])
        XCTAssertEqual(DayFeed.date(of: sf(2026, 12, 24, 23)), "2026-12-24")
    }

    func testASwimUsesLatestWhereItReachesAndItsDayFileBeyond() {
        var day = ParsedFeeds()
        day.current = [Point(t: sf(2026, 12, 25), v: -1), Point(t: sf(2026, 12, 26), v: -1)]
        let days = ["2026-12-25": day]
        XCTAssertEqual(DayFeed.feeds(at: sf(2026, 12, 23), latest: latest, days: days).current, latest.current)
        let far = DayFeed.feeds(at: sf(2026, 12, 25, 8), latest: latest, days: days)
        XCTAssertEqual(far.current, day.current)
        XCTAssertEqual(far.citySamples, latest.citySamples)
        XCTAssertEqual(Glance(at: sf(2026, 12, 25, 8), feeds: far).speedText, "1.0 kt")
    }

    func testDayFilesExtendTheDataAfterItEnds() {
        var day = ParsedFeeds()
        // Overlaps the end of latest: only what comes after is added.
        day.current = [Point(t: sf(2026, 12, 24), v: 9), Point(t: sf(2026, 12, 24, 12), v: -1), Point(t: sf(2026, 12, 25), v: 1)]
        day.tideHiLo = [Event(t: sf(2026, 12, 24, 10), type: "H", v: 5), Event(t: sf(2026, 12, 24, 16), type: "L", v: 1)]
        var base = latest
        base.tideHiLo = [Event(t: sf(2026, 12, 23, 22), type: "L", v: 0)]
        let f = DayFeed.extend(base, with: ["2026-12-24": day])
        XCTAssertEqual(f.current?.map(\.t), [sf(2026, 12, 21), sf(2026, 12, 24, 6), sf(2026, 12, 24, 12), sf(2026, 12, 25)])
        XCTAssertEqual(f.tideHiLo?.count, 3)
        XCTAssertEqual(f.tide?.last?.t ?? .distantPast >= sf(2026, 12, 24, 16), true)
    }

    func testTheNextDayLoadsNearTheEndAndOnlyWhilePublished() {
        let now = sf(2026, 12, 21, 17)
        // Data ends Thursday 6 am.
        let end = sf(2026, 12, 24, 6)
        XCTAssertNil(DayFeed.nextDay(scrolledTo: sf(2026, 12, 23, 12), dataEnd: end, now: now))
        XCTAssertEqual(DayFeed.nextDay(scrolledTo: sf(2026, 12, 23, 20), dataEnd: end, now: now), "2026-12-24")
        // The API publishes 90 days, through Mar 20, 2027.
        XCTAssertEqual(DayFeed.nextDay(scrolledTo: sf(2027, 3, 20, 20), dataEnd: sf(2027, 3, 20, 23), now: now), nil)
        XCTAssertEqual(DayFeed.nextDay(scrolledTo: sf(2027, 3, 20, 1), dataEnd: sf(2027, 3, 20, 6), now: now), "2027-03-20")
    }
}
