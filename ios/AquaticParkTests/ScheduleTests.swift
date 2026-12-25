import XCTest
@testable import AquaticPark

/// Swim sessions and their Live Activities (ios/BEHAVIOR.md, "Swims").
final class ScheduleTests: XCTestCase {
    private let cal = Schedule.calendar
    private func sf(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func testAWeeklySwimHappensOnItsWeekdaysAtItsTime() {
        // Monday to Thursday at 4 pm. Dec 21, 2026 is a Monday.
        let s = Schedule(start: sf(2026, 1, 1, 16), weekdays: [2, 3, 4, 5])
        let starts = s.occurrences(from: sf(2026, 12, 21), to: sf(2026, 12, 28)).map(\.start)
        XCTAssertEqual(starts, [sf(2026, 12, 21, 16), sf(2026, 12, 22, 16), sf(2026, 12, 23, 16), sf(2026, 12, 24, 16)])
    }

    func testAOneTimeSwimHappensOnce() {
        let s = Schedule(start: sf(2027, 1, 1, 8, 40))
        XCTAssertEqual(s.occurrences(from: sf(2026, 12, 21), to: sf(2027, 2, 1)).map(\.start), [sf(2027, 1, 1, 8, 40)])
        XCTAssertEqual(s.occurrences(from: sf(2027, 1, 2), to: sf(2027, 2, 1)), [])
    }

    func testASwimIsUpcomingUntilItStarts() {
        let s = Schedule(start: sf(2026, 1, 1, 16), weekdays: [2])
        XCTAssertEqual(s.occurrences(from: sf(2026, 12, 21, 16), to: sf(2026, 12, 22)).map(\.start), [sf(2026, 12, 21, 16)])
        XCTAssertEqual(s.occurrences(from: sf(2026, 12, 21, 16, 1), to: sf(2026, 12, 22)), [])
    }

    func testTheTimeStaysPutAcrossDaylightSaving() {
        // Daylight saving starts on Sunday, Mar 14, 2027.
        let s = Schedule(start: sf(2026, 1, 1, 8), weekdays: Set(1...7))
        let starts = s.occurrences(from: sf(2027, 3, 13), to: sf(2027, 3, 16))
        XCTAssertEqual(starts.map { cal.component(.hour, from: $0.start) }, [8, 8, 8])
        XCTAssertEqual(starts[2].start.timeIntervalSince(starts[1].start), 23 * 3600 + 3600)
        XCTAssertEqual(starts[1].start.timeIntervalSince(starts[0].start), 23 * 3600)
    }

    func testTurningRepeatsOnPreselectsTheDatesWeekday() {
        // Dec 22, 2026 is a Tuesday.
        var s = Schedule(start: sf(2026, 12, 22, 16)), days = RepeatDays(s)
        days.setRepeats(true, for: &s, now: sf(2026, 12, 21))
        XCTAssertEqual(s.weekdays, [3])
        // The user didn't choose Tuesday, so with another date, it's that date's weekday.
        days.setRepeats(false, for: &s, now: sf(2026, 12, 21))
        s.start = sf(2026, 12, 24, 16)
        days.setRepeats(true, for: &s, now: sf(2026, 12, 21))
        XCTAssertEqual(s.weekdays, [5])
    }

    func testTurningRepeatsOffTakesTheNextUpcomingDate() {
        // Mondays and Thursdays at 4 pm, saved long ago. Dec 21, 2026 is a Monday.
        let saved = Schedule(start: sf(2026, 1, 1, 16), weekdays: [2, 5])
        for (now, next) in [(sf(2026, 12, 21, 15), sf(2026, 12, 21, 16)), (sf(2026, 12, 21, 17), sf(2026, 12, 24, 16))] {
            var s = saved, days = RepeatDays(s)
            days.setRepeats(false, for: &s, now: now)
            XCTAssertFalse(s.repeats)
            XCTAssertEqual(s.start, next)
        }
        // Only today, already started: a week from now.
        var s = Schedule(start: sf(2026, 1, 1, 16), weekdays: [2]), days = RepeatDays(s)
        days.setRepeats(false, for: &s, now: sf(2026, 12, 21, 17))
        XCTAssertEqual(s.start, sf(2026, 12, 28, 16))
    }

    func testTurningRepeatsOffAndOnKeepsTheChosenDays() {
        var s = Schedule(start: sf(2026, 1, 1, 16), weekdays: [2, 5]), days = RepeatDays(s)
        days.toggle(7, for: &s)
        days.setRepeats(false, for: &s, now: sf(2026, 12, 21))
        s.start = sf(2026, 12, 23, 16)
        days.setRepeats(true, for: &s, now: sf(2026, 12, 21))
        XCTAssertEqual(s.weekdays, [2, 5, 7])
    }

    func testTheLastSelectedDayCantBeTurnedOff() {
        var s = Schedule(start: sf(2026, 1, 1, 16), weekdays: [2, 5]), days = RepeatDays(s)
        days.toggle(2, for: &s)
        days.toggle(5, for: &s)
        XCTAssertEqual(s.weekdays, [5])
    }

    func testTheRepeatTextReadsLikeTheClockApp() {
        let t = sf(2027, 1, 1, 8, 40)
        XCTAssertEqual(Schedule(start: t, weekdays: Set(1...7)).repeatText, "Every day")
        XCTAssertEqual(Schedule(start: t, weekdays: Set(2...6)).repeatText, "Weekdays")
        XCTAssertEqual(Schedule(start: t, weekdays: [1, 7]).repeatText, "Weekends")
        XCTAssertEqual(Schedule(start: t, weekdays: [5, 2, 3, 4]).repeatText, "Mon Tue Wed Thu")
        XCTAssertEqual(Schedule(start: t, weekdays: [1, 6]).repeatText, "Fri Sun")
        XCTAssertEqual(Schedule(start: t).repeatText, "Fri, Jan 1, 2027")
        XCTAssertEqual(Schedule(label: "Polar bear", start: t).summary, "Polar bear, Fri, Jan 1, 2027")
        // In the list, the days stay together when a long one wraps.
        XCTAssertEqual(Schedule(label: "Morning swim", start: t, weekdays: [2, 4, 6]).wrappingSummary, "Morning swim, Mon\u{00A0}Wed\u{00A0}Fri")
    }

    func testTheListShowsAWeekOfSwimsAndTheNextOfEachSessionBeyond() {
        let now = sf(2026, 12, 21, 9)
        let daily = Schedule(label: "Daily", start: sf(2026, 1, 1, 7), weekdays: Set(1...7))
        let newYear = Schedule(label: "Polar bear", start: sf(2027, 1, 1, 8, 40))
        let past = Schedule(start: sf(2026, 12, 1, 8))
        let list = ScheduleOccurrence.list([daily, newYear, past], now: now)
        // Dec 22 to 28 at 7 am, then Jan 1.
        XCTAssertEqual(list.filter { $0.session == daily }.count, 7)
        XCTAssertEqual(list.last?.start, sf(2027, 1, 1, 8, 40))
        XCTAssertFalse(list.contains { $0.session == past })
        XCTAssertEqual(Schedules.pruned([daily, newYear, past], now: now), [daily, newYear])
    }

    func testSessionsAreSavedAsJSON() {
        let d = UserDefaults(suiteName: "ScheduleTests")!
        d.removePersistentDomain(forName: "ScheduleTests")
        let s = [Schedule(label: "Friday", start: sf(2026, 1, 1, 8), weekdays: [6])]
        Schedules.save(s, to: d)
        XCTAssertEqual(Schedules.load(d), s)
    }

    // MARK: - Live Activities

    private func ids(_ p: SchedulePlanner.Plan) -> [String] { p.request.map(\.id) }
    private func hm(_ d: Date) -> [Int] { let c = cal.dateComponents([.hour, .minute], from: d); return [c.hour!, c.minute!] }

    func testA4pmSwimWith2And10HoursBefore() {
        // 10 hours before is 6 am and 2 hours before is 2 pm, the same day.
        let s = Schedule(start: sf(2026, 12, 23, 16), hoursBefore: [2, 10], atStart: false)
        let plan = SchedulePlanner.plan(sessions: [s], now: sf(2026, 12, 22, 21), existing: [])
        XCTAssertEqual(plan.request.map(\.startAt), [sf(2026, 12, 23, 6), sf(2026, 12, 23, 14)])
        XCTAssertEqual(plan.request.map(\.hours), [10, 2])
        XCTAssertEqual(SchedulePlanner.appearsText(start: s.start, hours: 10), "6:00 AM")
        XCTAssertEqual(SchedulePlanner.appearsText(start: s.start, hours: 2), "2:00 PM")
    }

    func testAnEarlySwimsEntryCanFallOnThePreviousDay() {
        let s = Schedule(start: sf(2026, 12, 23, 6, 30), hoursBefore: [2, 10], atStart: false)
        let plan = SchedulePlanner.plan(sessions: [s], now: sf(2026, 12, 22, 12), existing: [])
        XCTAssertEqual(plan.request.map(\.startAt), [sf(2026, 12, 22, 20, 30), sf(2026, 12, 23, 4, 30)])
        XCTAssertEqual(plan.request.map(\.otherDay), [true, false])
        XCTAssertEqual(SchedulePlanner.appearsText(start: s.start, hours: 10), "8:30 PM the day before")
    }

    func testEachEntryHandsOverToTheNext() {
        // Only one at a time: 6 am hands over to 2 pm, 2 pm to the start at 4 pm, which stays 8 hours.
        let s = Schedule(start: sf(2026, 12, 23, 16), hoursBefore: [2, 10])
        let plan = SchedulePlanner.plan(sessions: [s], now: sf(2026, 12, 22, 21), existing: [])
        XCTAssertEqual(plan.request.map(\.endAt), [sf(2026, 12, 23, 14), sf(2026, 12, 23, 16), sf(2026, 12, 24, 0)])
        let all = ids(plan)
        XCTAssertEqual(SchedulePlanner.plan(sessions: [s], now: sf(2026, 12, 23, 13, 59), existing: all).end, [])
        XCTAssertEqual(SchedulePlanner.plan(sessions: [s], now: sf(2026, 12, 23, 14, 1), existing: all).end, [all[0]])
        XCTAssertEqual(SchedulePlanner.plan(sessions: [s], now: sf(2026, 12, 23, 16, 1), existing: Array(all.dropFirst())).end, [all[1]])
        XCTAssertEqual(SchedulePlanner.plan(sessions: [s], now: sf(2026, 12, 24, 0, 1), existing: [all[2]]).end, [all[2]])
        // 20 hours before leaves a gap: iOS ends it after 8 hours, at 4 am, before 2 pm.
        let far = Schedule(start: sf(2026, 12, 23, 16), hoursBefore: [2, 20])
        XCTAssertEqual(SchedulePlanner.plan(sessions: [far], now: sf(2026, 12, 22, 12), existing: []).request.first?.endAt, sf(2026, 12, 23, 4))
    }

    func testASwimCloserThanAnEntryStartsItNow() {
        let s = Schedule(start: sf(2026, 12, 22, 16), hoursBefore: [2, 10], atStart: false)
        let plan = SchedulePlanner.plan(sessions: [s], now: sf(2026, 12, 22, 9), existing: [])
        // 10 hours before (6 am) is past but still before 2 pm, so it starts now.
        XCTAssertEqual(plan.request.map(\.startAt), [nil, sf(2026, 12, 22, 14)])
    }

    func testEntriesAreSortedWithoutDuplicatesWithinADay() {
        var s = Schedule(start: sf(2026, 12, 23, 16))
        XCTAssertEqual(s.hoursBefore, [SchedulePlanner.defaultHours])
        s.hoursBefore = [10, 2, 10, 0, 30]
        XCTAssertEqual(s.hoursBefore, [2, 10])
        XCTAssertEqual(SchedulePlanner.hourChoices, 1...24)
    }

    func testOnlyAFewNearestLiveActivitiesAreScheduled() {
        let s = Schedule(start: sf(2026, 1, 1, 7), weekdays: Set(1...7), hoursBefore: [2, 10])
        let plan = SchedulePlanner.plan(sessions: [s], now: sf(2026, 12, 21, 12), existing: [])
        XCTAssertEqual(plan.request.count, SchedulePlanner.limit)
        XCTAssertEqual(plan.request.compactMap(\.startAt), plan.request.compactMap(\.startAt).sorted())
        XCTAssertEqual(plan.request.compactMap(\.startAt).first, sf(2026, 12, 21, 21))
    }

    func testAlreadyRequestedOnesAreLeftAlone() {
        let s = Schedule(start: sf(2026, 12, 22, 16))
        let first = SchedulePlanner.plan(sessions: [s], now: sf(2026, 12, 22, 9), existing: [])
        let plan = SchedulePlanner.plan(sessions: [s], now: sf(2026, 12, 22, 10), existing: ids(first))
        XCTAssertEqual(plan.request.count, 0)
        XCTAssertEqual(plan.end, [])
    }

    func testDeletedAndChangedSwimsAreEnded() {
        var s = Schedule(start: sf(2026, 12, 22, 16), atStart: false)
        let old = ids(SchedulePlanner.plan(sessions: [s], now: sf(2026, 12, 22, 9), existing: []))
        XCTAssertEqual(SchedulePlanner.plan(sessions: [], now: sf(2026, 12, 22, 9), existing: old).end, old)
        s.label = "Moved"; s.start = sf(2026, 12, 22, 17)
        let changed = SchedulePlanner.plan(sessions: [s], now: sf(2026, 12, 22, 9), existing: old)
        XCTAssertEqual(changed.end, old)
        XCTAssertEqual(changed.request.map(\.occurrence.start), [sf(2026, 12, 22, 17)])
        // Removing an entry ends its Live Activity; the others stay.
        s.hoursBefore = [2, 6]
        let two = ids(SchedulePlanner.plan(sessions: [s], now: sf(2026, 12, 22, 9), existing: []))
        s.hoursBefore = [2]
        XCTAssertEqual(SchedulePlanner.plan(sessions: [s], now: sf(2026, 12, 22, 9), existing: two).end, [two[0]])
    }

    func testDismissingOneEntryKeepsTheOthersAndShowOnLockScreenBringsItBack() {
        let s = Schedule(start: sf(2026, 12, 23, 16), hoursBefore: [2, 10], atStart: false)
        let now = sf(2026, 12, 23, 7)
        let first = SchedulePlanner.plan(sessions: [s], now: now, existing: [])
        var log = ScheduleActivityLog()
        log.requested(first.request, now: now)
        let (early, late) = (first.request[0].id, first.request[1].id)
        // The 6 am one is dismissed; the 2 pm one is still waiting.
        XCTAssertEqual(log.dismissed(live: [late], now: now), [early])
        XCTAssertEqual(SchedulePlanner.plan(sessions: [s], now: now, existing: [late], requested: log.ids).request.count, 0)
        // Once the 2 pm one takes over, the 6 am one no longer counts as dismissed.
        XCTAssertEqual(log.dismissed(live: [late], now: sf(2026, 12, 23, 14, 1)), [])
        // "Show on lock screen" brings back the dismissed one, starting now.
        log.forget(occurrence: first.request[0].occurrence.id)
        let again = SchedulePlanner.plan(sessions: [s], now: now, existing: [late], requested: log.ids)
        XCTAssertEqual(again.request.map(\.id), [early])
        XCTAssertNil(again.request[0].startAt)
        XCTAssertEqual(ScheduleActivityLog.occurrence(of: early), first.request[0].occurrence.id)
    }

    func testSessionsSavedByBuilds32And33KeepTheirTimes() throws {
        func decode(_ json: String) throws -> Schedule { try JSONDecoder().decode(Schedule.self, from: Data(json.utf8)) }
        let start = sf(2026, 12, 23, 6, 30).timeIntervalSinceReferenceDate
        // Build 32: no choice saved, so the default.
        XCTAssertEqual(try decode(#"{"id":"6F1C2B9E-3A4D-4E5F-8A7B-1C2D3E4F5A6B","label":"","start":\#(start),"weekdays":[]}"#).hoursBefore, [4])
        // Build 33: "Appears" 2 hours before, a preparation at 8 pm: 10.5 hours, so 10 or 11.
        let prep = sf(2026, 1, 1, 20).timeIntervalSinceReferenceDate
        let b33 = try decode(#"{"id":"6F1C2B9E-3A4D-4E5F-8A7B-1C2D3E4F5A6B","label":"","start":\#(start),"weekdays":[2],"leadHours":2,"prepTime":\#(prep)}"#)
        XCTAssertEqual(b33.hoursBefore, [2, 11])
        // A 4 pm swim with a preparation at 8 am: 8 hours before.
        let four = sf(2026, 12, 23, 16).timeIntervalSinceReferenceDate, eight = sf(2026, 1, 1, 8).timeIntervalSinceReferenceDate
        XCTAssertEqual(try decode(#"{"id":"6F1C2B9E-3A4D-4E5F-8A7B-1C2D3E4F5A6B","label":"","start":\#(four),"weekdays":[],"leadHours":4,"prepTime":\#(eight)}"#).hoursBefore, [4, 8])
        // Saved again, it keeps the list.
        XCTAssertEqual(try JSONDecoder().decode(Schedule.self, from: JSONEncoder().encode(b33)).hoursBefore, [2, 11])
    }

    func testTheFooterSaysOneAtATime() {
        XCTAssertEqual(SchedulePlanner.explanation(Schedule(start: sf(2026, 12, 23, 16), hoursBefore: [2])),
                       "Each appears that many hours before the start. The last ends when the one at the start appears. At start shows the current conditions for 8 hours.")
        XCTAssertEqual(SchedulePlanner.explanation(Schedule(start: sf(2026, 12, 23, 16), hoursBefore: [2, 20], atStart: false)),
                       "Each appears that many hours before the start. One shows at a time: each ends when the next appears. iOS ends a Live Activity after 8 hours, so there can be a gap. The last ends at the start.")
        XCTAssertEqual(SchedulePlanner.explanation(Schedule(start: sf(2026, 12, 23, 16), hoursBefore: [], atStart: false)), "No Live Activity.")
    }

    func testTheStartAndTheEntriesInEachCombination() throws {
        let now = sf(2026, 12, 23, 9)
        func plan(_ hours: [Int], _ atStart: Bool) -> [ScheduleAlert] {
            SchedulePlanner.plan(sessions: [Schedule(start: sf(2026, 12, 23, 16), hoursBefore: hours, atStart: atStart)], now: now, existing: []).request
        }
        // Entries and the start: the start shows current conditions from 4 pm for 8 hours.
        let both = plan([2], true)
        XCTAssertEqual(both.map(\.startAt), [sf(2026, 12, 23, 14), sf(2026, 12, 23, 16)])
        XCTAssertEqual(both.last?.current, true)
        XCTAssertEqual(both.last?.endAt, sf(2026, 12, 24, 0))
        // Only the start.
        XCTAssertEqual(plan([], true).map(\.startAt), [sf(2026, 12, 23, 16)])
        // Only entries: nothing at the start, and the last ends there.
        XCTAssertEqual(plan([2], false).map(\.endAt), [sf(2026, 12, 23, 16)])
        // Neither.
        XCTAssertEqual(plan([], false), [])
        // The start counts toward the limit, nearest first.
        let daily = Schedule(start: sf(2026, 1, 1, 16), weekdays: Set(1...7), hoursBefore: [2, 10])
        XCTAssertEqual(SchedulePlanner.plan(sessions: [daily], now: now, existing: []).request.count, SchedulePlanner.limit)
        // Dismissing the start one keeps the others, and "Show on lock screen" brings it back.
        var log = ScheduleActivityLog()
        log.requested(both, now: now)
        XCTAssertEqual(log.dismissed(live: [both[0].id], now: sf(2026, 12, 23, 17)), [both[1].id])
        // Saved earlier, the start is on.
        let json = #"{"id":"6F1C2B9E-3A4D-4E5F-8A7B-1C2D3E4F5A6B","label":"","start":0,"weekdays":[],"hoursBefore":[2]}"#
        XCTAssertTrue(try JSONDecoder().decode(Schedule.self, from: Data(json.utf8)).atStart)
        XCTAssertEqual(SchedulePlanner.appearsText(start: sf(2026, 12, 23, 16), hours: 0), "4:00 PM")
    }

    func testAtSwimShowsTheForecastForTheSwimsStart() {
        let start = sf(2026, 12, 23, 16), appears = sf(2026, 12, 23, 14)
        // Scheduled the night before, updated at 2:30 pm: always the forecast for 4 pm.
        for now in [sf(2026, 12, 22, 21), sf(2026, 12, 23, 14, 30)] {
            let t = SchedulePlanner.conditionsTime(start: start, appears: appears, now: now, current: false)
            XCTAssertEqual(t, start)
            XCTAssertEqual(SchedulePlanner.header(start: start, startText: "4:00\u{00A0}pm", time: t, current: false, stale: false),
                           .init(caption: "Scheduled", time: "4:00\u{00A0}pm", subtitle: nil, ahead: true))
        }
    }

    func testNowShowsTheConditionsWhenItLastUpdatedWithTheirTime() {
        let start = sf(2026, 12, 23, 16), appears = sf(2026, 12, 23, 14)
        // Scheduled the night before for 2 pm, it can only carry the forecast for 2 pm.
        let scheduled = SchedulePlanner.conditionsTime(start: start, appears: appears, now: sf(2026, 12, 22, 21), current: true)
        XCTAssertEqual(scheduled, appears)
        XCTAssertEqual(SchedulePlanner.header(start: start, startText: "4:00\u{00A0}pm", time: scheduled, current: true, stale: false),
                       .init(caption: "Now", time: "2:00\u{00A0}pm", subtitle: "Starts 4:00\u{00A0}pm"))
        // An hour later with no update, iOS marks it stale: "As of".
        XCTAssertEqual(SchedulePlanner.header(start: start, startText: "4:00\u{00A0}pm", time: scheduled, current: true, stale: true).caption, "As of")
        // A refresh at 3:10 pm brings it up to then.
        let later = SchedulePlanner.conditionsTime(start: start, appears: appears, now: sf(2026, 12, 23, 15, 10), current: true)
        XCTAssertEqual(later, sf(2026, 12, 23, 15, 10))
        XCTAssertEqual(SchedulePlanner.header(start: start, startText: "4:00\u{00A0}pm", time: later, current: true, stale: false).time, "3:10\u{00A0}pm")
    }

    func testAfterTheSwimStartsBothShowTheLatest() {
        let start = sf(2026, 12, 23, 16), appears = sf(2026, 12, 23, 14), now = sf(2026, 12, 23, 17, 5)
        for current in [false, true] {
            let t = SchedulePlanner.conditionsTime(start: start, appears: appears, now: now, current: current)
            XCTAssertEqual(t, now)
            XCTAssertEqual(SchedulePlanner.header(start: start, startText: "4:00\u{00A0}pm", time: t, current: current, stale: false),
                           .init(caption: "Now", time: "5:05\u{00A0}pm", subtitle: "Started 4:00\u{00A0}pm"))
        }
    }

    func testRefreshesEvery15MinutesOnlyWhileCurrentConditionsShow() {
        // 4 pm start; 10 hours before (6 am) shows scheduled, 2 hours before (2 pm) shows now.
        let s = Schedule(start: sf(2026, 12, 23, 16), hoursBefore: [2, 10], nowHours: [2])
        func interval(_ h: Int, _ m: Int = 0) -> TimeInterval { SchedulePlanner.refreshInterval(sessions: [s], now: sf(2026, 12, 23, h, m)) }
        XCTAssertEqual(interval(4), 3600)        // Nothing showing.
        XCTAssertEqual(interval(8), 3600)        // Scheduled is showing: its numbers don't change.
        XCTAssertEqual(interval(13, 15), 900)    // Now appears within the hour.
        XCTAssertEqual(interval(14, 30), 900)    // Now is showing.
        XCTAssertEqual(interval(17), 900)        // After the start, all show current conditions.
        XCTAssertEqual(interval(22, 30), 900)    // The one at the start shows current conditions until midnight.
        XCTAssertEqual(SchedulePlanner.refreshInterval(sessions: [s], now: sf(2026, 12, 24, 0, 30)), 3600)   // Over.
        // An entry showing scheduled whose start comes within the hour.
        let sched = Schedule(start: sf(2026, 12, 23, 16), hoursBefore: [2])
        XCTAssertEqual(SchedulePlanner.refreshInterval(sessions: [sched], now: sf(2026, 12, 23, 14, 30)), 3600)
        XCTAssertEqual(SchedulePlanner.refreshInterval(sessions: [sched], now: sf(2026, 12, 23, 15, 15)), 900)
        XCTAssertEqual(SchedulePlanner.refreshInterval(sessions: [], now: sf(2026, 12, 23, 15)), 3600)
    }

    func testAScheduleThatCantBeReadNeverLosesTheOthersOrTheSavedData() throws {
        let d = UserDefaults(suiteName: "ScheduleSafetyTests")!
        d.removePersistentDomain(forName: "ScheduleSafetyTests")
        let good = Schedule(label: "Kept", start: sf(2026, 12, 23, 16))
        let goodJSON = String(data: try JSONEncoder().encode(good), encoding: .utf8)!
        let saved = Data("[\(goodJSON),{\"id\":\"not a uuid\"}]".utf8)
        d.set(saved, forKey: Schedules.key)
        // The readable one loads; the unreadable one doesn't empty the list.
        XCTAssertEqual(Schedules.load(d).map(\.label), ["Kept"])
        // Saving over it keeps a copy of what was there.
        Schedules.save([good], to: d)
        XCTAssertEqual(d.data(forKey: Schedules.unreadableKey), saved)
        XCTAssertEqual(Schedules.load(d), [good])
    }

    func testEachEntryChoosesItsConditions() throws {
        // 10 hours before shows scheduled; 2 hours before shows now.
        var s = Schedule(start: sf(2026, 12, 23, 16), hoursBefore: [2, 10], nowHours: [2], atStart: false)
        let plan = SchedulePlanner.plan(sessions: [s], now: sf(2026, 12, 22, 21), existing: [])
        XCTAssertEqual(plan.request.map(\.hours), [10, 2])
        XCTAssertEqual(plan.request.map(\.current), [false, true])
        // Saved and loaded, the choice stays with its entry; removing the entry removes it.
        XCTAssertEqual(try JSONDecoder().decode(Schedule.self, from: JSONEncoder().encode(s)).nowHours, [2])
        s.hoursBefore = [10]
        XCTAssertEqual(s.nowHours, [])
        // Changing one entry's choice reschedules only that one.
        s.hoursBefore = [2, 10]
        let before = plan.request.map(\.id)
        s.nowHours = [2, 10]
        let after = SchedulePlanner.plan(sessions: [s], now: sf(2026, 12, 22, 21), existing: before)
        XCTAssertEqual(after.end, [before[0]])
        XCTAssertEqual(after.request.map(\.hours), [10])
        XCTAssertEqual(ScheduleActivityLog.occurrence(of: after.request[0].id), after.request[0].occurrence.id)
        // Schedules saved by builds 32 to 34 show scheduled.
        let json = #"{"id":"6F1C2B9E-3A4D-4E5F-8A7B-1C2D3E4F5A6B","label":"","start":0,"weekdays":[],"hoursBefore":[2,10]}"#
        XCTAssertEqual(try JSONDecoder().decode(Schedule.self, from: Data(json.utf8)).nowHours, [])
    }

    func testAfterTheStartTheActivityShowsTheLatestConditions() {
        let start = sf(2026, 12, 22, 16)
        XCTAssertEqual(SchedulePlanner.conditionsTime(start: start, appears: start - 7200, now: sf(2026, 12, 22, 13), current: false), start)
        XCTAssertEqual(SchedulePlanner.conditionsTime(start: start, appears: start - 7200, now: sf(2026, 12, 22, 17), current: false), sf(2026, 12, 22, 17))
    }

    func testTheActivityCarriesTheConditionsWhereTheDataReaches() {
        var f = ParsedFeeds()
        let t0 = sf(2026, 12, 22, 12)
        f.current = [Point(t: t0, v: 1), Point(t: t0 + 7200, v: 1.4)]
        f.currentEvents = [Event(t: t0 - 3600, type: "slack", v: 0), Event(t: t0 + 7200, type: "flood", v: 1.4)]
        f.windMph = [Point(t: t0, v: 11.5), Point(t: t0 + 7200, v: 11.5)]
        let c = ScheduleConditions(Glance(at: t0 + 3600, feeds: f), fahrenheit: true)
        XCTAssertTrue(c.covered)
        XCTAssertEqual(c.speedText, "1.2 kt")
        XCTAssertEqual(c.kindAfterSpeed, "building flood", "lowercase after the speed")
        XCTAssertEqual(c.windText, "10 kt")
        XCTAssertFalse(ScheduleConditions(Glance(at: t0 + 3 * 3600, feeds: f), fahrenheit: true).covered)
        XCTAssertNil(c.warning)
        f.cityStatus = "discharge"
        XCTAssertEqual(ScheduleConditions(Glance(at: t0 + 3600, feeds: f), fahrenheit: true).warning, .discharge)
        XCTAssertEqual(ScheduleConditions(Glance(at: t0 + 3 * 3600, feeds: f), fahrenheit: true).warning, .discharge, "shows even where the current doesn't reach")
    }

    func testTheActivityCountsTheWarningsAgeWhenItsDrawn() {
        var f = ParsedFeeds()
        f.cityStatus = "posted"; f.cityStatusDate = "2026-12-22"
        let swim = sf(2026, 12, 23, 6)
        func state(now: Date) -> ScheduleConditions { ScheduleConditions(Glance(at: swim, feeds: f, now: now), fahrenheit: true, statusDate: f.cityStatusDate) }
        let evening = state(now: sf(2026, 12, 22, 20))
        XCTAssertEqual(evening.beach(now: sf(2026, 12, 22, 20)).shortText(), "Unsafe · today")
        XCTAssertEqual(evening.beach(now: sf(2026, 12, 23, 5)).shortText(), "Unsafe · 1d ago")
        XCTAssertNotEqual(evening, state(now: sf(2026, 12, 23, 5)), "a new day is an update, so the app redraws it")
    }

    /// A Live Activity already running when the app updates keeps the state an older build saved.
    func testAnActivityFromBuild37StillDecodes() throws {
        let old = #"{"speedText":"1.2 kt","kind":"Building flood","direction":1,"tilt":30,"length":0.8,"next":"Slack 3:40 pm","waterTempF":58,"windKt":12,"windFrom":"NW","windArrow":"↘","fahrenheit":true,"time":820000000}"#
        let c = try JSONDecoder().decode(ScheduleConditions.self, from: Data(old.utf8))
        XCTAssertEqual(c.speedText, "1.2 kt")
        XCTAssertNil(c.warning)
        XCTAssertEqual([c.windText, c.shortWindText], ["12 kt NW ↘", "12 kt ↘"])
        XCTAssertNil(c.beach(now: Date()).shortText())
        // Build 38 saved a warning without its day.
        let b38 = try JSONDecoder().decode(ScheduleConditions.self, from: Data(old.replacingOccurrences(of: "{\"speed", with: "{\"warning\":\"discharge\",\"speed").utf8))
        XCTAssertEqual(b38.beach(now: Date()).shortText(), "Unsafe")
        var new = c; new.warning = .closed; new.warningDate = "2026-12-22"; new.warningDays = 0
        XCTAssertEqual(try JSONDecoder().decode(ScheduleConditions.self, from: JSONEncoder().encode(new)), new)
    }

    func testAScheduledActivitysWaterTemperatureIsAForecastUntilTheStart() {
        let start = sf(2026, 12, 22, 16)
        var c = ScheduleConditions(Glance(at: start, feeds: ParsedFeeds()), fahrenheit: true)
        c.waterTempF = 58
        func text(current: Bool, time: Date, stale: Bool) -> String? {
            c.waterText(ahead: SchedulePlanner.header(start: start, startText: "4:00 pm", time: time, current: current, stale: stale).ahead)
        }
        XCTAssertEqual(text(current: false, time: start, stale: false), "Forecast 58°F")
        XCTAssertEqual(text(current: false, time: start, stale: true), "58°F", "iOS marks it stale at the start")
        XCTAssertEqual(text(current: true, time: start - 7200, stale: false), "58°F", "Now")
        XCTAssertEqual(text(current: false, time: start + 3600, stale: false), "58°F", "after the start")
    }
}

/// Day files for swims beyond v1/latest.json (ios/BEHAVIOR.md, "Swims").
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
