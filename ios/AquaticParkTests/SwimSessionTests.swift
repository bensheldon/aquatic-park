import XCTest
@testable import AquaticPark

/// Swim sessions and their Live Activities (ios/BEHAVIOR.md, "Swims").
final class SwimSessionTests: XCTestCase {
    private let cal = SwimSession.calendar
    private func sf(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func testAWeeklySwimHappensOnItsWeekdaysAtItsTime() {
        // Monday to Thursday at 4 pm. Dec 21, 2026 is a Monday.
        let s = SwimSession(start: sf(2026, 1, 1, 16), weekdays: [2, 3, 4, 5])
        let starts = s.occurrences(from: sf(2026, 12, 21), to: sf(2026, 12, 28)).map(\.start)
        XCTAssertEqual(starts, [sf(2026, 12, 21, 16), sf(2026, 12, 22, 16), sf(2026, 12, 23, 16), sf(2026, 12, 24, 16)])
    }

    func testAOneTimeSwimHappensOnce() {
        let s = SwimSession(start: sf(2027, 1, 1, 8, 40))
        XCTAssertEqual(s.occurrences(from: sf(2026, 12, 21), to: sf(2027, 2, 1)).map(\.start), [sf(2027, 1, 1, 8, 40)])
        XCTAssertEqual(s.occurrences(from: sf(2027, 1, 2), to: sf(2027, 2, 1)), [])
    }

    func testASwimIsUpcomingUntilItStarts() {
        let s = SwimSession(start: sf(2026, 1, 1, 16), weekdays: [2])
        XCTAssertEqual(s.occurrences(from: sf(2026, 12, 21, 16), to: sf(2026, 12, 22)).map(\.start), [sf(2026, 12, 21, 16)])
        XCTAssertEqual(s.occurrences(from: sf(2026, 12, 21, 16, 1), to: sf(2026, 12, 22)), [])
    }

    func testTheTimeStaysPutAcrossDaylightSaving() {
        // Daylight saving starts on Sunday, Mar 14, 2027.
        let s = SwimSession(start: sf(2026, 1, 1, 8), weekdays: Set(1...7))
        let starts = s.occurrences(from: sf(2027, 3, 13), to: sf(2027, 3, 16))
        XCTAssertEqual(starts.map { cal.component(.hour, from: $0.start) }, [8, 8, 8])
        XCTAssertEqual(starts[2].start.timeIntervalSince(starts[1].start), 23 * 3600 + 3600)
        XCTAssertEqual(starts[1].start.timeIntervalSince(starts[0].start), 23 * 3600)
    }

    func testTheRepeatTextReadsLikeTheClockApp() {
        let t = sf(2027, 1, 1, 8, 40)
        XCTAssertEqual(SwimSession(start: t, weekdays: Set(1...7)).repeatText, "Every day")
        XCTAssertEqual(SwimSession(start: t, weekdays: Set(2...6)).repeatText, "Weekdays")
        XCTAssertEqual(SwimSession(start: t, weekdays: [1, 7]).repeatText, "Weekends")
        XCTAssertEqual(SwimSession(start: t, weekdays: [5, 2, 3, 4]).repeatText, "Mon Tue Wed Thu")
        XCTAssertEqual(SwimSession(start: t, weekdays: [1, 6]).repeatText, "Fri Sun")
        XCTAssertEqual(SwimSession(start: t).repeatText, "Fri, Jan 1, 2027")
        XCTAssertEqual(SwimSession(label: "Polar bear", start: t).summary, "Polar bear, Fri, Jan 1, 2027")
    }

    func testTheListShowsAWeekOfSwimsAndTheNextOfEachSessionBeyond() {
        let now = sf(2026, 12, 21, 9)
        let daily = SwimSession(label: "Daily", start: sf(2026, 1, 1, 7), weekdays: Set(1...7))
        let newYear = SwimSession(label: "Polar bear", start: sf(2027, 1, 1, 8, 40))
        let past = SwimSession(start: sf(2026, 12, 1, 8))
        let list = SwimOccurrence.list([daily, newYear, past], now: now)
        // Dec 22 to 28 at 7 am, then Jan 1.
        XCTAssertEqual(list.filter { $0.session == daily }.count, 7)
        XCTAssertEqual(list.last?.start, sf(2027, 1, 1, 8, 40))
        XCTAssertFalse(list.contains { $0.session == past })
        XCTAssertEqual(SwimSessions.pruned([daily, newYear, past], now: now), [daily, newYear])
    }

    func testSessionsAreSavedAsJSON() {
        let d = UserDefaults(suiteName: "SwimSessionTests")!
        d.removePersistentDomain(forName: "SwimSessionTests")
        let s = [SwimSession(label: "Friday", start: sf(2026, 1, 1, 8), weekdays: [6])]
        SwimSessions.save(s, to: d)
        XCTAssertEqual(SwimSessions.load(d), s)
    }

    // MARK: - Live Activities

    func testALiveActivityIsScheduledFourHoursAhead() {
        let s = SwimSession(start: sf(2026, 12, 22, 16))
        let plan = SwimPlanner.plan(sessions: [s], now: sf(2026, 12, 22, 9), existing: [])
        XCTAssertEqual(plan.request.map(\.occurrence.start), [sf(2026, 12, 22, 16)])
        XCTAssertEqual(plan.request.map(\.startAt), [sf(2026, 12, 22, 12)])
    }

    func testASwimLessThanFourHoursAwayStartsNow() {
        let s = SwimSession(start: sf(2026, 12, 22, 16))
        let plan = SwimPlanner.plan(sessions: [s], now: sf(2026, 12, 22, 14), existing: [])
        XCTAssertEqual(plan.request.count, 1)
        XCTAssertNil(plan.request[0].startAt)
    }

    func testOnlySwimsWithinAFewDaysAndAtMostFour() {
        let s = SwimSession(start: sf(2026, 1, 1, 7), weekdays: Set(1...7))
        let plan = SwimPlanner.plan(sessions: [s], now: sf(2026, 12, 21, 12), existing: [])
        XCTAssertEqual(plan.request.map(\.occurrence.start), [sf(2026, 12, 22, 7), sf(2026, 12, 23, 7), sf(2026, 12, 24, 7)])
        let busy = SwimSession(start: sf(2026, 1, 1, 18), weekdays: Set(1...7))
        XCTAssertEqual(SwimPlanner.plan(sessions: [s, busy], now: sf(2026, 12, 21, 8), existing: []).request.count, SwimPlanner.limit)
    }

    func testAlreadyRequestedSwimsAreLeftAlone() {
        let s = SwimSession(start: sf(2026, 12, 22, 16))
        let id = s.occurrences(from: sf(2026, 12, 22), to: sf(2026, 12, 23))[0].id
        let plan = SwimPlanner.plan(sessions: [s], now: sf(2026, 12, 22, 9), existing: [id])
        XCTAssertEqual(plan.request.count, 0)
        XCTAssertEqual(plan.end, [])
    }

    func testDeletedAndChangedSwimsAreEnded() {
        var s = SwimSession(start: sf(2026, 12, 22, 16))
        let old = s.occurrences(from: sf(2026, 12, 22), to: sf(2026, 12, 23))[0].id
        // Deleted.
        XCTAssertEqual(SwimPlanner.plan(sessions: [], now: sf(2026, 12, 22, 9), existing: [old]).end, [old])
        // Changed: the old one ends and a new one is requested.
        s.label = "Moved"; s.start = sf(2026, 12, 22, 17)
        let changed = SwimPlanner.plan(sessions: [s], now: sf(2026, 12, 22, 9), existing: [old])
        XCTAssertEqual(changed.end, [old])
        XCTAssertEqual(changed.request.map(\.occurrence.start), [sf(2026, 12, 22, 17)])
    }

    func testAStartedSwimKeepsItsActivityForFourHours() {
        let s = SwimSession(start: sf(2026, 12, 22, 16))
        let id = s.occurrences(from: sf(2026, 12, 22), to: sf(2026, 12, 23))[0].id
        XCTAssertEqual(SwimPlanner.plan(sessions: [s], now: sf(2026, 12, 22, 19, 59), existing: [id]).end, [])
        XCTAssertEqual(SwimPlanner.plan(sessions: [s], now: sf(2026, 12, 22, 20, 1), existing: [id]).end, [id])
    }

    func testAfterTheStartTheActivityShowsTheLatestConditions() {
        let start = sf(2026, 12, 22, 16)
        XCTAssertEqual(SwimPlanner.conditionsTime(start: start, now: sf(2026, 12, 22, 13)), start)
        XCTAssertEqual(SwimPlanner.conditionsTime(start: start, now: sf(2026, 12, 22, 17)), sf(2026, 12, 22, 17))
    }

    func testTheActivityCarriesTheConditionsWhereTheDataReaches() {
        var f = ParsedFeeds()
        let t0 = sf(2026, 12, 22, 12)
        f.current = [Point(t: t0, v: 1), Point(t: t0 + 7200, v: 1.4)]
        f.currentEvents = [Event(t: t0 - 3600, type: "slack", v: 0), Event(t: t0 + 7200, type: "flood", v: 1.4)]
        f.windMph = [Point(t: t0, v: 11.5), Point(t: t0 + 7200, v: 11.5)]
        let c = SwimConditions(Glance(at: t0 + 3600, feeds: f), fahrenheit: true)
        XCTAssertTrue(c.covered)
        XCTAssertEqual(c.speedText, "1.2 kt")
        XCTAssertEqual(c.windText, "10 kt")
        XCTAssertFalse(SwimConditions(Glance(at: t0 + 3 * 3600, feeds: f), fahrenheit: true).covered)
    }

    func testTheUserPicksHowLongBeforeWithinEightHoursInAll() {
        let s = SwimSession(start: sf(2026, 12, 22, 16))
        let early = SwimPlanner.plan(sessions: [s], now: sf(2026, 12, 22, 9), existing: [], leadHours: 6)
        XCTAssertEqual(early.request.map(\.startAt), [sf(2026, 12, 22, 10)])
        // 6 before leaves 2 after.
        let id = early.request[0].occurrence.id
        XCTAssertEqual(SwimPlanner.plan(sessions: [s], now: sf(2026, 12, 22, 17, 59), existing: [id], leadHours: 6).end, [])
        XCTAssertEqual(SwimPlanner.plan(sessions: [s], now: sf(2026, 12, 22, 18, 1), existing: [id], leadHours: 6).end, [id])

        let d = UserDefaults(suiteName: "SwimLeadTests")!
        d.removePersistentDomain(forName: "SwimLeadTests")
        XCTAssertEqual(SwimPlanner.leadHours(d), 4)
        d.set(9, forKey: SwimPlanner.leadKey)
        XCTAssertEqual(SwimPlanner.leadHours(d), 4)
        d.set(2, forKey: SwimPlanner.leadKey)
        XCTAssertEqual(SwimPlanner.leadHours(d), 2)

        XCTAssertEqual(SwimPlanner.explanation(lead: 4), "Appears 4 hours before your swim and stays 4 hours after it starts. iOS shows a Live Activity for at most 8 hours.")
        XCTAssertEqual(SwimPlanner.explanation(lead: 7), "Appears 7 hours before your swim and stays 1 hour after it starts. iOS shows a Live Activity for at most 8 hours.")
    }
}

/// Day files for swims beyond v1/latest.json (ios/BEHAVIOR.md, "Swims").
final class DayFeedTests: XCTestCase {
    private let cal = SwimSession.calendar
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
