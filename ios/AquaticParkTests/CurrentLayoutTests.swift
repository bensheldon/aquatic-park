import XCTest
@testable import AquaticPark

/// The Current tab's layout on a small iPhone.
final class CurrentLayoutTests: XCTestCase {
    func testTheTidePanelGivesTheCurrentChartRoomOnlyOnASmallIPhone() {
        // The room for both on an iPhone SE, and on an iPhone 18 Pro Max.
        XCTAssertEqual(CurrentLayout.panelHeight(available: 423), 127)
        XCTAssertEqual(CurrentLayout.panelHeight(available: 668), 160)
    }

    func testAPeaksLabelsAreHeldInsideAShortChartThenFade() throws {
        let inside = try XCTUnwrap(CurrentLayout.peakLabels(y: 100, viewport: 216))
        XCTAssertEqual(inside.y, 100); XCTAssertEqual(inside.opacity, 1)
        // Their speed would be cut off at the top, and their time at the bottom.
        let top = try XCTUnwrap(CurrentLayout.peakLabels(y: 6, viewport: 216))
        XCTAssertEqual(top.y, 14); XCTAssertEqual(top.opacity, 1)
        let bottom = try XCTUnwrap(CurrentLayout.peakLabels(y: 212, viewport: 216))
        XCTAssertEqual(bottom.y, 202); XCTAssertEqual(bottom.opacity, 1)
        XCTAssertLessThan(try XCTUnwrap(CurrentLayout.peakLabels(y: -3, viewport: 216)).opacity, 1)
        XCTAssertNil(CurrentLayout.peakLabels(y: -10, viewport: 216))
    }

    func testALineCrossesAPeaksLabelsExceptBetweenThem() {
        XCTAssertFalse(CurrentLayout.lineCrosses(labelsAt: 108, lineY: 108))
        XCTAssertTrue(CurrentLayout.lineCrosses(labelsAt: 119, lineY: 108))
        XCTAssertTrue(CurrentLayout.lineCrosses(labelsAt: 97, lineY: 108))
        XCTAssertFalse(CurrentLayout.lineCrosses(labelsAt: 130, lineY: 108))
    }
}
