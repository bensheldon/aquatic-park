import XCTest
@testable import AquaticPark

/// The room kept for the tab bar.
final class TabBarRoomTests: XCTestCase {
    func testAClosedDuoKeepsOnlyTheHomeIndicatorsRoom() {
        let atSide = TabBarRoom.isAtSide(leading: 0, trailing: 84)
        XCTAssertTrue(atSide)
        XCTAssertTrue(TabBarRoom.isAtSide(leading: 84, trailing: 0))
        XCTAssertEqual(TabBarRoom.bottom(inset: 34, atSide: atSide, saved: 90), 34)
        XCTAssertNil(TabBarRoom.toSave(inset: 34, atSide: atSide, traveling: false, saved: 90))
    }

    func testOtherIPhonesKeepTheTabBarsRoomWhileItIsHidden() {
        XCTAssertFalse(TabBarRoom.isAtSide(leading: 0, trailing: 0))
        // 34 with a home indicator, 0 with a home button.
        for hidden: CGFloat in [34, 0] {
            XCTAssertEqual(TabBarRoom.bottom(inset: hidden, atSide: false, saved: 83), 83)
        }
    }

    func testOnlyAShowingTabBarIsSaved() {
        func save(_ inset: CGFloat, traveling: Bool = false, saved: Double = 90) -> Double? {
            TabBarRoom.toSave(inset: inset, atSide: false, traveling: traveling, saved: saved)
        }
        XCTAssertEqual(save(83.3), 83, "the first measurement takes the place of the guess")
        XCTAssertNil(save(34), "back at now, but the tab bar isn't back yet")
        XCTAssertNil(save(83, traveling: true))
        XCTAssertNil(save(81, saved: 83), "a little smaller while it moves")
        XCTAssertEqual(save(85, saved: 83), 85)
    }

    func testTheKeyboardIsNotTakenForATabBar() {
        XCTAssertNil(TabBarRoom.toSave(inset: 382, atSide: false, traveling: false, saved: 84))
        // An earlier version could save the keyboard's height.
        XCTAssertEqual(TabBarRoom.bottom(inset: 84, atSide: false, saved: 382), 90)
        XCTAssertEqual(TabBarRoom.toSave(inset: 84, atSide: false, traveling: false, saved: 382), 84)
    }
}
