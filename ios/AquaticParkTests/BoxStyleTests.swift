import SwiftUI
import XCTest
@testable import AquaticPark

/// The rounded boxes behind each tab's content.
@MainActor final class BoxStyleTests: XCTestCase {
    func testABoxNeverMovesOrResizesWhatIsInIt() {
        func size(_ view: some View) -> CGSize { UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 400, height: 800)) }
        let chart = Color.clear.frame(width: 300, height: 100)
        XCTAssertEqual(size(chart.box(top: 8, bottom: -20, coversCorners: true)), size(chart))
        XCTAssertEqual(size(chart.box(.top, top: 2, bottom: 12)), size(chart))
    }

    func testOnlyTheCornersOutsideABoxAreCovered() {
        let rect = CGRect(x: 0, y: 0, width: 300, height: 100)
        let whole = BoxCorners().path(in: rect), bottom = BoxCorners(part: .bottom).path(in: rect)
        let topLeft = CGPoint(x: 1, y: 1), bottomRight = CGPoint(x: 299, y: 99)
        XCTAssertTrue(whole.contains(topLeft)); XCTAssertTrue(whole.contains(bottomRight))
        XCTAssertFalse(bottom.contains(topLeft)); XCTAssertTrue(bottom.contains(bottomRight))
        for p in [CGPoint(x: 150, y: 50), CGPoint(x: 1, y: 50), CGPoint(x: 150, y: 99)] { XCTAssertFalse(whole.contains(p)) }
    }
}
