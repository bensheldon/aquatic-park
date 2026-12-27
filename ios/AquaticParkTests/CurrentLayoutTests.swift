import XCTest
@testable import AquaticPark

/// The Current tab's layout.
final class CurrentLayoutTests: XCTestCase {
    func testTheTidePanelGivesTheCurrentChartRoomOnlyOnASmallIPhone() {
        // The room for both on an iPhone SE, and on an iPhone 18 Pro Max.
        XCTAssertEqual(CurrentLayout.panelHeight(available: 423), 127)
        XCTAssertEqual(CurrentLayout.panelHeight(available: 668), 160)
    }

    func testAPeaksLabelsAreHeldInsideTheChartThenFade() throws {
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

    func testATimeLabelKeepsClearOfTheChartAndAPeaksLabels() {
        func x(_ width: CGFloat, peak: CGPoint) -> CGFloat { CurrentLayout.timeLabelX(width: width, y: 100, ebbPeaks: [peak]) }
        let far = CGPoint(x: 72, y: 200)
        // In line with the box's text, but a wide one, such as "Wed", ends before the chart's lines.
        XCTAssertEqual(x(14, peak: far), BoxStyle.padding)
        XCTAssertLessThan(x(24, peak: far) + 24, CurrentLayout.gutter)
        // Beside a strong ebb's labels, it moves toward the box's edge, but never past it.
        XCTAssertEqual(x(14, peak: CGPoint(x: 78, y: 110)), 9)
        XCTAssertEqual(x(24, peak: CGPoint(x: 72, y: 100)), 0)
    }

    func testTheTideCurveLeavesRoomForItsLabels() {
        let t = Date(timeIntervalSince1970: 0)
        // The tide panel on a small iPhone, and on the others.
        for height: CGFloat in [127, 160] {
            let scale = TideScale(curve: [Point(t: t, v: 0.3), Point(t: t + 3600, v: 5.8)], height: height)
            // Labels are about 15 points tall. The highest's fits in the panel, and the lowest's is over the hours.
            XCTAssertGreaterThanOrEqual(scale.labelY(5.8, high: true) - 7.5, 0)
            XCTAssertLessThanOrEqual(scale.labelY(0.3, high: false) + 7.5, height - TideScale.axis + 1)
            XCTAssertLessThan(scale.labelY(5.8, high: true) + 7.5, scale.y(5.8))
            XCTAssertGreaterThan(scale.labelY(0.3, high: false) - 7.5, scale.y(0.3))
        }
    }
}
