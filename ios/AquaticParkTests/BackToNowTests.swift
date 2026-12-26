import XCTest
@testable import AquaticPark

/// The Back to now icon (ios/BEHAVIOR.md, "Time and Back to now").
final class BackToNowTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testTheIconPointsLeftAtALaterTime() {
        XCTAssertEqual(BackToNow.symbol(showing: now + 121, now: now), "arrow.uturn.left")
        XCTAssertEqual(BackToNow.symbol(showing: now + 36 * 3600, now: now), "arrow.uturn.left")
    }

    func testTheIconPointsRightAtAnEarlierTime() {
        XCTAssertEqual(BackToNow.symbol(showing: now - 121, now: now), "arrow.uturn.right")
        XCTAssertEqual(BackToNow.symbol(showing: now - 12 * 3600, now: now), "arrow.uturn.right")
    }

    func testTheIconTurnsWhenNowPassesTheTimeShown() {
        let time = now + 900
        XCTAssertEqual(BackToNow.symbol(showing: time, now: now), "arrow.uturn.left")
        XCTAssertEqual(BackToNow.symbol(showing: time, now: now + 1800), "arrow.uturn.right")
    }

    func testBothIconsAreTheSameSize() throws {
        let font = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        let left = try XCTUnwrap(UIImage(systemName: BackToNow.symbol(showing: now + 3600, now: now), withConfiguration: font))
        let right = try XCTUnwrap(UIImage(systemName: BackToNow.symbol(showing: now - 3600, now: now), withConfiguration: font))
        XCTAssertEqual(left.size, right.size)
    }
}
