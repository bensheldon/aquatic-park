import XCTest

/// Turning an iPad changes the layout, and nothing else. `bin/ci` runs these on an iPad.
final class WideLayoutUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPhones stay upright")
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        app?.terminate()
        app = nil
        XCUIDevice.shared.orientation = .portrait
    }

    func launch(_ args: [String]) {
        app = XCUIApplication()
        app.launchArguments = args
        app.launch()
    }

    func rotate(_ orientation: UIDeviceOrientation) {
        XCUIDevice.shared.orientation = orientation
        let turned = expectation(for: NSPredicate { app, _ in
            let size = (app as! XCUIApplication).frame.size
            return (size.width > size.height) == orientation.isLandscape
        }, evaluatedWith: app)
        wait(for: [turned], timeout: 10)
    }

    var backToNow: XCUIElement { app.buttons["backToNow"] }

    func testRotatingKeepsTheTabAndTheSelectedTime() {
        for tab in ["current", "water"] {
            launch(["-startTab", tab, "-scrubHours", "30"])
            XCTAssertTrue(backToNow.waitForExistence(timeout: 20), tab)
            let time = app.staticTexts["selectedTime"].firstMatch, shown = time.label
            let day = app.buttons.matching(NSPredicate(format: "isSelected == true AND label CONTAINS ','")).firstMatch.label
            for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
                rotate(orientation)
                XCTAssertTrue(time.waitForExistence(timeout: 5), tab)
                XCTAssertEqual(time.label, shown, tab)
                XCTAssertTrue(app.buttons[day].isSelected, tab)
                XCTAssertTrue(backToNow.isHittable, tab)
            }
            // The bar has room of its own above the day picker.
            XCTAssertLessThanOrEqual(backToNow.frame.maxY, app.buttons[day].frame.minY + 1, tab)
            app.terminate()
        }
    }

    func testBackToNowDoesNotMoveTheChart() {
        launch(["-startTab", "current", "-scrubHours", "3"])
        XCTAssertTrue(backToNow.waitForExistence(timeout: 20))
        let time = app.staticTexts["selectedTime"].firstMatch
        let before = time.frame.minY
        backToNow.tap()
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: backToNow)
        wait(for: [gone], timeout: 10)
        XCTAssertEqual(time.frame.minY, before, accuracy: 1)
    }
}
