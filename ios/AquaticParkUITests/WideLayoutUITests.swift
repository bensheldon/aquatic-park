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

    func testEveryTabShowsAtTheBottom() {
        launch([])
        // Once the labels have today's values, which are longer than the tabs' names.
        XCTAssertTrue(app.buttons["Conditions"].firstMatch.waitForNonExistence(timeout: 20))
        func check(_ window: String) {
            XCTAssertEqual(app.tabBars.buttons.count, 5, window)
            for tab in app.tabBars.buttons.allElementsBoundByIndex {
                XCTAssertTrue(tab.isHittable, "\(tab.label), \(window)")
                XCTAssertGreaterThan(tab.frame.minY, app.windows.firstMatch.frame.maxY - 100, "\(tab.label), \(window)")
            }
        }
        check("upright")
        rotate(.landscapeLeft)
        check("rotated")
        rotate(.portrait)
        for width: CGFloat in [780, 700, 620] where width < app.windows.firstMatch.frame.width {
            resize(toWidth: width, height: 900)
            XCTAssertEqual(app.windows.firstMatch.frame.width, width, accuracy: 20)
            check("\(app.windows.firstMatch.frame.width) wide")
        }
        resize(toWidth: 2000, height: 2000)
    }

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
            // In place of the tab bar, below the chart.
            XCTAssertGreaterThan(backToNow.frame.minY, app.windows.firstMatch.frame.maxY - 100, tab)
            app.terminate()
        }
    }

    func testBackToNowDoesNotMoveTheChart() {
        // The app measures the tab bar when it shows it. Only a test starts away from now, without it.
        launch(["-startTab", "current"])
        XCTAssertTrue(app.staticTexts["selectedTime"].firstMatch.waitForExistence(timeout: 20))
        app.terminate()
        launch(["-startTab", "current", "-scrubHours", "3"])
        XCTAssertTrue(backToNow.waitForExistence(timeout: 20))
        let time = app.staticTexts["selectedTime"].firstMatch
        let before = time.frame.minY
        backToNow.tap()
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: backToNow)
        wait(for: [gone], timeout: 10)
        XCTAssertEqual(time.frame.minY, before, accuracy: 1)
    }

    func testTheWindowsButtonsDoNotCoverTheFirstDay() {
        launch(["-startTab", "current"])
        let format = DateFormatter(); format.locale = Locale(identifier: "en_US"); format.dateFormat = "EEEE, MMMM d"
        format.timeZone = TimeZone(identifier: "America/Los_Angeles")
        let yesterday = app.buttons[format.string(from: Date() - 86400)].firstMatch, window = app.windows.firstMatch
        XCTAssertTrue(yesterday.waitForExistence(timeout: 20))
        resize(toWidth: 700, height: 900)
        XCTAssertEqual(window.frame.width, 700, accuracy: 20)
        // The buttons take about 60 points, and the day's number is in the middle of its button.
        XCTAssertGreaterThan(yesterday.frame.midX - 18, window.frame.minX + 60)
        resize(toWidth: 2000, height: 2000)
    }

    /// Never saves, so it leaves the simulator's own schedules alone.
    func testRotatingAndOtherTabsKeepAnUnsavedSchedule() {
        launch(["-startTab", "schedule"])
        let add = app.buttons["addSwim"].firstMatch, label = app.textFields["label"]
        XCTAssertTrue(add.waitForExistence(timeout: 20))
        add.tap()
        XCTAssertTrue(label.waitForExistence(timeout: 10))
        label.tap()
        label.typeText("Unsaved")
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            rotate(orientation)
            XCTAssertTrue(label.waitForExistence(timeout: 5))
            XCTAssertEqual(label.value as? String, "Unsaved")
            // Beside the list, not over it.
            XCTAssertTrue(add.isHittable)
        }
        // The keyboard covers the tab bar.
        label.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        app.buttons["Live"].firstMatch.tap()
        XCTAssertTrue(label.waitForNonExistence(timeout: 5))
        app.buttons["Schedule"].firstMatch.tap()
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        XCTAssertEqual(label.value as? String, "Unsaved")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(label.waitForNonExistence(timeout: 5))
    }

    func testTypingInTheEditorDoesNotMoveTheCharts() {
        launch(["-startTab", "current"])
        let tide = app.staticTexts["Tide · Pier 41"].firstMatch, label = app.textFields["label"]
        XCTAssertTrue(tide.waitForExistence(timeout: 20))
        let before = tide.frame.minY
        app.terminate()
        launch(["-startTab", "schedule"])
        XCTAssertTrue(app.buttons["addSwim"].firstMatch.waitForExistence(timeout: 20))
        app.buttons["addSwim"].firstMatch.tap()
        XCTAssertTrue(label.waitForExistence(timeout: 10))
        label.tap()
        label.typeText("Unsaved")
        rotate(.landscapeLeft)
        rotate(.portrait)
        label.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        app.tabBars.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(tide.waitForExistence(timeout: 5))
        XCTAssertEqual(tide.frame.minY, before, accuracy: 1)
    }

    /// Drags the window's bottom right corner, as its user does. iPadOS keeps the window centered, so
    /// its size changes by twice as much as the corner moves.
    func resize(toWidth width: CGFloat, height: CGFloat) {
        let origin = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero), size = app.windows.firstMatch.frame.size
        origin.withOffset(CGVector(dx: size.width - 5, dy: size.height - 5))
            .press(forDuration: 0.3, thenDragTo: origin.withOffset(CGVector(dx: (size.width + width) / 2 - 5, dy: (size.height + height) / 2 - 5)), withVelocity: 400, thenHoldForDuration: 0.3)
    }

    func testResizingTheWindowKeepsAnUnsavedSchedule() {
        launch(["-startTab", "schedule"])
        let add = app.buttons["addSwim"].firstMatch, label = app.textFields["label"], window = app.windows.firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 20))
        add.tap()
        XCTAssertTrue(label.waitForExistence(timeout: 10))
        label.tap()
        label.typeText("Unsaved\n")
        let full = window.frame.size
        // Too narrow for two boxes, so the editor is a sheet over the list. Then wide again.
        resize(toWidth: 420, height: 800)
        XCTAssertLessThan(window.frame.width, 600)
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        XCTAssertEqual(label.value as? String, "Unsaved")
        XCTAssertFalse(add.isHittable)
        resize(toWidth: full.width - 5, height: full.height - 5)
        XCTAssertGreaterThan(window.frame.width, 600)
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        XCTAssertEqual(label.value as? String, "Unsaved")
        XCTAssertTrue(add.isHittable)
        app.buttons["Cancel"].firstMatch.tap()
    }
}
