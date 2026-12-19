import XCTest
@testable import AquaticPark

/// When the app checks the API again (ios/BEHAVIOR.md, "Data").
final class RefreshTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testAfterAFailedCheckTheAppChecksAgainWhenItBecomesActive() {
        XCTAssertTrue(Refresh.onActive(now: now, updatedAt: now.addingTimeInterval(-60), offline: true))
    }

    func testAfterAGoodCheckTheAppWaitsAnHour() {
        XCTAssertFalse(Refresh.onActive(now: now, updatedAt: now.addingTimeInterval(-60), offline: false))
        XCTAssertTrue(Refresh.onActive(now: now, updatedAt: now.addingTimeInterval(-3601), offline: false))
        XCTAssertTrue(Refresh.onActive(now: now, updatedAt: nil, offline: false), "never updated")
    }

    func testTheFooterSaysWhenTheAppLastUpdated() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = sfTimeZone
        let at = cal.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 9, minute: 5))!
        XCTAssertEqual(FooterText.text(updatedAt: at, offline: false, now: at.addingTimeInterval(600)), "Updated 9:05 AM")
        XCTAssertEqual(FooterText.text(updatedAt: at, offline: true, now: at.addingTimeInterval(600)), "Offline · updated 9:05 AM")
        XCTAssertEqual(FooterText.text(updatedAt: at, offline: true, now: at.addingTimeInterval(86400)), "Offline · updated yesterday 9:05 AM")
    }

    func testAFailedCheckIsRetriedInAMinute() {
        XCTAssertEqual(Refresh.next(offline: true), 60)
        XCTAssertEqual(Refresh.next(offline: false), 3600)
    }
}
