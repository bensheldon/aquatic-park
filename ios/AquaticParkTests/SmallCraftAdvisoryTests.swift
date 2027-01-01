import XCTest
@testable import AquaticPark

/// The small craft advisory on the Live tab, in the list of values and on Live Activities.
final class SmallCraftAdvisoryTests: XCTestCase {
    private var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = sfTimeZone; return c }()
    /// A time in December 2026. The 17th is a Thursday.
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    private func sentence(_ starts: Date, _ ends: Date, at time: Date) -> String? {
        ConditionsSummary.advisoryText(.init(advisories: [.init(starts: starts, ends: ends)]), time)?.replacingOccurrences(of: "\u{00A0}", with: " ")
    }
    private func row(_ starts: Date, _ ends: Date, at time: Date) -> String? {
        let a = SmallCraftAdvisory(starts: starts, ends: ends)
        return SmallCraftAdvisory.shown([a], at: time)?.rowText(at: time)
    }

    func testOneInEffectSaysWhenItEnds() {
        XCTAssertEqual(sentence(at(17, 11), at(17, 21), at: at(17, 14, 10)), "Small craft advisory until 9:00 pm.")
        XCTAssertEqual(row(at(17, 11), at(17, 21), at: at(17, 14, 10)), "Until 9:00 PM")
        XCTAssertEqual(sentence(at(17, 11), at(18, 3), at: at(17, 14, 10)), "Small craft advisory until tomorrow at 3:00 am.")
        XCTAssertEqual(row(at(17, 11), at(18, 3), at: at(17, 14, 10)), "Until Fri 3:00 AM")
    }

    func testOneLaterTodaySaysWhenItStarts() {
        XCTAssertEqual(sentence(at(17, 15), at(17, 21), at: at(17, 14, 10)), "Small craft advisory from 3:00 pm until 9:00 pm.")
        XCTAssertEqual(row(at(17, 15), at(17, 21), at: at(17, 14, 10)), "From 3:00 PM")
        XCTAssertEqual(sentence(at(17, 15), at(18, 3), at: at(17, 14, 10)), "Small craft advisory from 3:00 pm until tomorrow at 3:00 am.")
    }

    func testOneTomorrowSaysItsDay() {
        XCTAssertEqual(sentence(at(18, 3), at(18, 9), at: at(17, 14, 10)), "Small craft advisory from tomorrow at 3:00 am until 9:00 am.")
        XCTAssertEqual(row(at(18, 3), at(18, 9), at: at(17, 14, 10)), "From Fri 3:00 AM")
        XCTAssertEqual(sentence(at(18, 9), at(19, 3), at: at(17, 14, 10)), "Small craft advisory from tomorrow at 9:00 am until Saturday at 3:00 am.")
    }

    func testOneShowsFrom24HoursAheadUntilItEnds() {
        let starts = at(18, 15), ends = at(18, 21)
        XCTAssertNil(row(starts, ends, at: at(17, 14, 59)))
        XCTAssertEqual(row(starts, ends, at: at(17, 15)), "From Fri 3:00 PM")
        XCTAssertEqual(row(starts, ends, at: starts), "Until 9:00 PM")
        XCTAssertNil(row(starts, ends, at: ends))
        XCTAssertNil(sentence(starts, ends, at: ends))
    }

    func testTheOneInEffectComesBeforeTheNextOne() {
        let now = SmallCraftAdvisory(starts: at(17, 11), ends: at(17, 21)), next = SmallCraftAdvisory(starts: at(18, 3), ends: at(18, 9))
        XCTAssertEqual(SmallCraftAdvisory.shown([now, next], at: at(17, 14)), now)
        XCTAssertEqual(SmallCraftAdvisory.shown([now, next], at: at(17, 21)), next)
    }

    func testTheSentenceFollowsTheWind() {
        var d = ConditionsSummary.Inputs()
        d.windMph = [Point(t: at(17, 11), v: 15), Point(t: at(18, 23), v: 15)]
        d.advisories = [.init(starts: at(17, 11), ends: at(17, 21))]
        let text = ConditionsSummary(d, at: at(17, 14)).paragraphs.map { $0.replacingOccurrences(of: "\u{00A0}", with: " ") }
        XCTAssertEqual(text, ["Wind is 13 kt for the next day. Small craft advisory until 9:00 pm."])
        d.windMph = []
        XCTAssertEqual(ConditionsSummary(d, at: at(17, 14)).paragraphs.count, 1, "without wind data too")
    }

    func testReadsTheAdvisoriesFromTheAPIAndLeavesOutOtherAlerts() throws {
        let json = #"{"marineAlerts":{"zone":"PZZ530","checkedAt":"2026-12-17T19:55:00Z","alerts":[{"event":"Small Craft Advisory","issued":"2026-12-17T10:00:00Z","starts":"2026-12-17T19:00:00Z","ends":"2026-12-18T05:00:00Z"},{"event":"Gale Warning","issued":"2026-12-17T10:00:00Z","starts":"2026-12-18T05:00:00Z","ends":"2026-12-18T11:00:00Z"}]}}"#
        XCTAssertEqual(try ParsedFeeds(api: Data(json.utf8)).advisories, [.init(starts: at(17, 11), ends: at(17, 21))])
        XCTAssertEqual(try ParsedFeeds(api: Data(#"{"marineAlerts":{"zone":"PZZ530","alerts":[]}}"#.utf8)).advisories, [], "none, which clears the last ones")
        XCTAssertNil(try ParsedFeeds(api: Data("{}".utf8)).advisories, "unknown, which keeps the last ones")
    }

    func testALiveActivityShowsItOnlyInEffectAndWithoutABeachWarning() {
        var f = ParsedFeeds()
        f.advisories = [.init(starts: at(17, 15), ends: at(17, 21))]
        func shows(_ t: Date) -> Bool { ScheduleConditions(Glance(at: t, feeds: f), fahrenheit: true).showsAdvisory }
        XCTAssertFalse(shows(at(17, 14)), "before it starts")
        XCTAssertTrue(shows(at(17, 17)))
        XCTAssertFalse(shows(at(17, 21)), "after it ends")
        f.cityStatus = "posted"; f.cityStatusDate = "2026-12-17"
        XCTAssertFalse(shows(at(17, 17)))
    }
}
