import XCTest
@testable import AquaticPark

final class WatchTimesTests: XCTestCase {
    func testEveryTimeIsShortWhenOneLineDoesntFit() {
        let t = Date(timeIntervalSince1970: 1_781_800_000)
        let events = [Event(t: t, type: "flood", v: 1.9), Event(t: t + 11_160, type: "slack", v: 0)]
        XCTAssertFalse(WatchTimes.short(events, width: 190))
        XCTAssertTrue(WatchTimes.short(events, width: 130))
        XCTAssertFalse(WatchTimes.short([events[1]], width: 130))
        XCTAssertTrue(WatchTimes.text(t, short: false).hasSuffix("m"))
        XCTAssertFalse(WatchTimes.text(t, short: true).hasSuffix("m"))
    }
}
