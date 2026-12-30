import XCTest
@testable import AquaticPark

/// The layout chosen for a window, and where the boxes go in it.
final class ScreenLayoutTests: XCTestCase {
    private func layout(_ w: CGFloat, _ h: CGFloat) -> ScreenLayout { ScreenLayout(window: CGSize(width: w, height: h)) }

    func testIPhonesAClosedDuoAndNarrowIPadWindowsKeepThePhoneLayout() {
        // An iPhone SE, the largest iPhone, a closed iPhone Duo beside its tab bar, and half an iPad mini.
        for (w, h) in [(375, 667), (440, 956), (382, 678), (378, 1158)] as [(CGFloat, CGFloat)] {
            XCTAssertEqual(layout(w, h), .phone, "\(w) x \(h)")
        }
    }

    func testWideWindowsStackWhenTallAndGoSideBySideWhenNot() {
        // An iPad mini, an open iPhone Duo and a 13-inch iPad.
        for (w, h) in [(756, 1158), (669, 951), (1032, 1376)] as [(CGFloat, CGFloat)] {
            XCTAssertEqual(layout(w, h), .stacked, "\(w) x \(h)")
            XCTAssertEqual(layout(h, w), .sideBySide, "\(h) x \(w)")
        }
        XCTAssertEqual(layout(756, 579), .sideBySide, "a short window")
    }

    func testOnlyAFoldAcrossTheMiddleDividesAView() {
        let size = CGSize(width: 637, height: 700)
        XCTAssertEqual(Fold.across(CGRect(x: 0, y: 380, width: 637, height: 17), in: size), 380...397)
        XCTAssertNil(Fold.across(CGRect(x: 310, y: 0, width: 17, height: 700), in: size), "up and down")
        XCTAssertNil(Fold.across(CGRect(x: 0, y: -8, width: 637, height: 17), in: size), "at the top")
    }

    func testTheLiveTabsBoxesFitWithoutOverlapping() {
        // The widths and heights above the dial: an iPad mini, a 13-inch iPad, and a short window.
        for (w, h) in [(724, 940), (1126, 540), (1000, 1160), (1344, 820), (724, 380)] as [(CGFloat, CGFloat)] {
            let f = LiveArrangement(sideBySide: w > h, height: h).frames(width: w)
            let name = "\(w) x \(h)"
            XCTAssertEqual(f.webcam.width / f.webcam.height, 16 / 9, accuracy: 0.02, name)
            XCTAssertFalse(f.webcam.intersects(f.summary), name)
            XCTAssertFalse(f.summary.intersects(f.footer), name)
            XCTAssertGreaterThanOrEqual(f.summary.width, LiveArrangement.summaryWidth, name)
            XCTAssertLessThanOrEqual(f.footer.maxY, h, name)
            XCTAssertLessThanOrEqual(f.webcam.maxY, h, name)
        }
    }

    func testBoxesStayOffTheFold() {
        let fold: ClosedRange<CGFloat> = 370...387
        let live = LiveArrangement(sideBySide: false, height: 690, fold: fold).frames(width: 637)
        XCTAssertLessThanOrEqual(live.webcam.maxY, fold.lowerBound)
        XCTAssertGreaterThanOrEqual(live.summary.minY, fold.upperBound)

        let charts = WideCharts(height: 780, fold: fold)
        XCTAssertLessThanOrEqual(charts.top, fold.lowerBound)
        // The tide's box starts 4 points above its label.
        XCTAssertEqual(780 - charts.tidePanel - 28 - 4, fold.upperBound)
        XCTAssertEqual(780 - charts.lowerChart - BoxStyle.gap, fold.upperBound)
    }

    func testAShortWindowKeepsRoomForTheCurrentAndTheTide() {
        // 756 x 579, without the bars and the day picker.
        let charts = WideCharts(height: 411, fold: nil)
        XCTAssertGreaterThanOrEqual(charts.top, 250)
        XCTAssertGreaterThanOrEqual(charts.tidePanel, 110)
    }

    func testTheDayPickerShowsMoreDaysInAWideWindow() {
        XCTAssertEqual(DayPicker.shown(width: 402), 8)
        XCTAssertEqual(DayPicker.shown(width: 756), 8)
        XCTAssertEqual(DayPicker.shown(width: 1158), 10)
    }
}
