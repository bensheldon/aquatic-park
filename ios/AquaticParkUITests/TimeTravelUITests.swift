import XCTest

/// Interaction rules from ios/BEHAVIOR.md that only show up in the running app.
/// `-clockRate 60` makes a minute of app time pass every second.
final class TimeTravelUITests: XCTestCase {
    enum TabIndex: Int { case current = 0, water, weather, camera, bay }

    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    // Close the app when each test ends. Otherwise the next test's launch has to close it first,
    // and on slow CI simulators that sometimes fails with "Failed to terminate".
    override func tearDown() {
        app?.terminate()
        app = nil
    }

    func launch(_ args: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-dataSource", "api", "-clockRate", "60"] + args
        app.launch()
        // The tab bar shows at now; during time travel the Back to now bar shows instead.
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 20) || backToNow.exists)
    }

    func tab(_ t: TabIndex) { app.tabBars.firstMatch.buttons.element(boundBy: t.rawValue).tap() }
    var backToNow: XCUIElement { app.buttons["backToNow"] }

    func assertAtNow(_ message: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(backToNow.exists, message, file: file, line: line)
    }

    func testSwitchingTabsLaterStaysAtNow() {
        launch()
        assertAtNow("launch")
        for (away, back) in [(TabIndex.bay, TabIndex.current), (.camera, .water), (.current, .bay)] {
            tab(away)
            sleep(4) // 4 minutes of app time
            tab(back)
            assertAtNow("back on tab \(back) after \(away)")
        }
    }

    func testComingBackFromTheBackgroundStaysAtNow() {
        launch()
        XCUIDevice.shared.press(.home)
        // Long enough for iOS to suspend the app, which stops its timers. That's when the bug
        // showed up: 20 minutes of app time.
        sleep(20)
        app.activate()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
        assertAtNow("after returning from the background")
    }

    func testScrubbedTimeShowsBackToNowUntilTapped() {
        launch(["-scrubHours", "3"])
        XCTAssertTrue(backToNow.waitForExistence(timeout: 10))
        // It fades in; a tap before it can be hit doesn't count.
        let hittable = expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: backToNow)
        wait(for: [hittable], timeout: 10)
        backToNow.tap()
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: backToNow)
        wait(for: [gone], timeout: 10)
        assertAtNow("after Back to now")
    }

    func testRefreshingWhileOfflineSaysOffline() {
        // Nothing listens on port 9, so every request to the API fails.
        // "Offline" normally shows for 3 seconds. On a slow CI simulator that can pass before the
        // test gets to look, so it shows for 10 here.
        launch(["-apiBaseURL", "http://127.0.0.1:9", "-offlineSeconds", "10"])
        tab(.current)
        XCTAssertTrue(app.tabBars.buttons["Offline"].waitForExistence(timeout: 10))
        // Then it goes back to the tab's own label.
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.tabBars.buttons["Offline"])
        wait(for: [gone], timeout: 20)
    }
}
