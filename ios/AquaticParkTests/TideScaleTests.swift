import XCTest
@testable import AquaticPark

/// The Current tab's tide chart's scale, and its line at 0 ft.
final class TideScaleTests: XCTestCase {
    private func scale(_ tides: [Double], height: CGFloat = 160) -> TideScale {
        TideScale(curve: tides.enumerated().map { Point(t: Date(timeIntervalSince1970: Double($0.offset) * 3600), v: $0.element) }, height: height)
    }

    func testZeroFeetIsBelowEveryLowAboveItAndAboveANegativeLow() {
        let above = scale([1.3, 5.8, 2.4]), below = scale([-1.4, 5.8, 2.4])
        XCTAssertGreaterThan(above.y(0), above.y(1.3))
        XCTAssertLessThan(below.y(0), below.y(-1.4))
    }

    func testZeroFeetIsInProportionOnTheScale() {
        // On a large iPhone, and on a small one.
        for height: CGFloat in [160, 127] {
            let scale = scale([1.3, 5.8], height: height)
            let bottom = height - TideScale.axis - TideScale.labelRoom
            XCTAssertEqual(scale.y(-2), bottom, accuracy: 0.001)
            XCTAssertEqual(scale.y(7.5), TideScale.top, accuracy: 0.001)
            XCTAssertEqual(scale.y(0), bottom - (bottom - TideScale.top) * 2 / 9.5, accuracy: 0.001)
        }
    }

    func testTheScaleStaysTheSameWhenAnotherDayLoads() {
        let before = scale([1.3, 5.8]), after = scale([1.3, 5.8, -1.9, 7.4])
        XCTAssertEqual(before.y(0), after.y(0))
        XCTAssertEqual(before.y(5.8), after.y(5.8))
    }

    func testATideBeyondTheUsualRangeStillFits() {
        let scale = scale([-3, 9])
        XCTAssertEqual(scale.y(-3), 160 - TideScale.axis - TideScale.labelRoom, accuracy: 0.001)
        XCTAssertEqual(scale.y(9), TideScale.top, accuracy: 0.001)
    }
}
