import XCTest
@testable import AquaticPark

/// The selected time: following now, time travel and Back to now.
@MainActor
final class ScrubTests: XCTestCase {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    func scrub(startHours: Double = 0) -> Scrub { Scrub(clock: { [unowned self] in now }, startHours: startHours) }

    func testStartsAtNow() {
        let s = scrub()
        XCTAssertTrue(s.followsNow)
        XCTAssertEqual(s.timeToShow, now)
    }

    func testAtNowFollowsTheClock() {
        // Leave a tab (or the app) at now; come back 15 minutes later: it shows the new now,
        // not the time it was parked at (which would count as traveling).
        let s = scrub()
        s.select(now)
        now += 15 * 60
        XCTAssertEqual(s.timeToShow, now)
        XCTAssertFalse(Scrub.isTraveling(s.timeToShow, now: now))
    }

    func testScrubbedAwayStaysPut() {
        let s = scrub()
        let later = now + 3 * 3600
        s.select(later)
        XCTAssertFalse(s.followsNow)
        now += 15 * 60
        XCTAssertEqual(s.timeToShow, later)
        XCTAssertTrue(Scrub.isTraveling(s.timeToShow, now: now))
    }

    func testScrubbingBackToNowFollowsNowAgain() {
        let s = scrub()
        s.select(now + 3 * 3600)
        s.select(now + 60)
        XCTAssertTrue(s.followsNow)
    }

    func testTravelThresholdIsTwoMinutes() {
        XCTAssertFalse(Scrub.isTraveling(now + 120, now: now))
        XCTAssertTrue(Scrub.isTraveling(now + 121, now: now))
        XCTAssertTrue(Scrub.isTraveling(now - 121, now: now))
    }

    func testOnlyATimeStillAheadIsAhead() {
        XCTAssertTrue(Scrub.isAhead(now + 121, now: now))
        XCTAssertFalse(Scrub.isAhead(now + 120, now: now), "still counts as now")
        XCTAssertFalse(Scrub.isAhead(now, now: now))
        XCTAssertFalse(Scrub.isAhead(now - 3600, now: now))
    }

    func testATemperatureSaysForecastOnlyAhead() {
        XCTAssertEqual(Temperature.text(54, fahrenheit: true, ahead: true), "Forecast 54°F")
        XCTAssertEqual(Temperature.text(54, fahrenheit: true, ahead: false), "54°F")
    }

    func testNoTemperatureWhereTheDataDoesNotReach() {
        let points = [Point(t: now, v: 50), Point(t: now + 3600, v: 54)]
        XCTAssertEqual(Temperature.at(now + 1800, in: points), 52)
        XCTAssertNil(Temperature.at(now + 3601, in: points))
        XCTAssertEqual(Temperature.at(now + 7200, in: points, grace: 3 * 3600), 54)
        XCTAssertNil(Temperature.at(now - 1, in: points))
    }

    func testScrubHoursLaunchArgumentStartsTraveling() {
        let s = scrub(startHours: 3)
        XCTAssertFalse(s.followsNow)
        XCTAssertEqual(s.timeToShow, now + 3 * 3600)
    }
}
