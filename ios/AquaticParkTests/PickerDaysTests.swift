import XCTest
@testable import AquaticPark

/// The days in the day picker, and where a tap on one goes.
final class PickerDaysTests: XCTestCase {
    private let cal = Schedule.calendar
    private func sf(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))! }

    func testTheRowRunsFromTwoDaysAgoToTheLastPublishedDay() {
        let days = PickerDays.all(today: sf(2026, 12, 26))
        XCTAssertEqual(days.first, sf(2026, 12, 24))
        XCTAssertEqual(days.last, sf(2027, 3, 25))
        // Daylight saving time starts on Mar 14: each day still starts at midnight, and none is there twice.
        XCTAssertEqual(days, days.map(cal.startOfDay(for:)))
        XCTAssertEqual(Set(days).count, 92)
    }

    func testAnotherDayKeepsTheTimeOfDayAcrossDaylightSaving() {
        // It starts on Mar 14, 2027, and ends on Nov 7.
        XCTAssertEqual(PickerDays.time(on: sf(2027, 3, 14), sameTimeAs: sf(2027, 3, 13, 16, 20)), sf(2027, 3, 14, 16, 20))
        XCTAssertEqual(PickerDays.time(on: sf(2027, 3, 13), sameTimeAs: sf(2027, 3, 15, 16, 20)), sf(2027, 3, 13, 16, 20))
        XCTAssertEqual(PickerDays.time(on: sf(2027, 11, 8), sameTimeAs: sf(2027, 11, 6, 9)), sf(2027, 11, 8, 9))
    }

    func testATimeTheClocksSkipBecomesTheNextOne() {
        XCTAssertEqual(PickerDays.time(on: sf(2027, 3, 14), sameTimeAs: sf(2027, 3, 13, 2, 30)), sf(2027, 3, 14, 3))
    }

    func testATimeThatComesTwiceIsTheFirstOne() {
        let t = PickerDays.time(on: sf(2027, 11, 7), sameTimeAs: sf(2027, 11, 6, 1, 30))
        XCTAssertEqual(t, sf(2027, 11, 7) + 1.5 * 3600)
    }

    func testYesterdayCanBePickedOnlyIfItHasDataAtTheSameTime() {
        func first(_ start: Date) -> Date? {
            PickerDays.available(at: sf(2026, 12, 26, 14), today: sf(2026, 12, 26), dataStart: start, dataEnd: nil)?.lowerBound
        }
        XCTAssertEqual(first(sf(2026, 12, 25, 14)), sf(2026, 12, 25))
        XCTAssertEqual(first(sf(2026, 12, 25, 15)), sf(2026, 12, 26))
        XCTAssertEqual(first(sf(2026, 12, 24, 13)), sf(2026, 12, 24))
    }

    func testTheLastDayIsTheLastOneWithDataAtTheSameTime() {
        func last(_ end: Date?) -> Date? {
            PickerDays.available(at: sf(2026, 12, 26, 14), today: sf(2026, 12, 26), dataStart: sf(2026, 12, 24), dataEnd: end)?.upperBound
        }
        XCTAssertEqual(last(nil), sf(2027, 3, 25), "loads as it's needed")
        XCTAssertEqual(last(sf(2027, 1, 3, 14)), sf(2027, 1, 3))
        XCTAssertEqual(last(sf(2027, 1, 3, 13)), sf(2027, 1, 2))
    }

    func testNoDayCanBePickedWithoutData() {
        XCTAssertNil(PickerDays.available(at: sf(2026, 12, 26, 14), today: sf(2026, 12, 26), dataStart: nil, dataEnd: nil))
    }
}
