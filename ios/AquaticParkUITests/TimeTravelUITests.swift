import XCTest

/// Interaction rules from ios/BEHAVIOR.md that only show up in the running app.
/// `-clockRate 60` makes a minute of app time pass every second.
final class TimeTravelUITests: XCTestCase {
    enum TabIndex: Int { case live = 0, current, water, bay }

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
        app.launchArguments = ["-startTab", "current", "-clockRate", "60"] + args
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
        for (away, back) in [(TabIndex.bay, TabIndex.current), (.live, .water), (.current, .bay)] {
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

    /// Flicks each tab's chart, and taps Back to now while it's still coasting.
    func testBackToNowStopsACoastingChart() throws {
        for (tab, later) in [("live", [true, false]), ("current", [true]), ("water", [false]), ("bay", [true])] {
            launch(["-startTab", tab])
            // The current chart scrolls up and down, and the others sideways.
            func point(_ p: Double) -> XCUICoordinate {
                app.coordinate(withNormalizedOffset: tab == "current" ? CGVector(dx: 0.5, dy: 0.25 + p * 0.4) : CGVector(dx: p, dy: tab == "water" ? 0.75 : 0.85))
            }
            for later in later {
                let (from, to) = later ? (point(0.7), point(0.3)) : (point(0.3), point(0.7))
                let name = "\(tab), \(later ? "later" : "earlier")"
                // Scroll slowly first: the bar shows, which says where to tap.
                from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
                XCTAssertTrue(backToNow.waitForExistence(timeout: 10), name)
                let bar = backToNow.frame
                let tap = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: bar.midX, dy: bar.midY))
                try withoutWaitingForScrolling {
                    from.press(forDuration: 0, thenDragTo: to, withVelocity: .fast, thenHoldForDuration: 0)
                    tap.tap()
                }
                let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: backToNow)
                wait(for: [gone], timeout: 5)
                sleep(3) // longer than a chart coasts
                assertAtNow("\(name): stays at now")
            }
            // The next scroll works as usual.
            point(0.7).press(forDuration: 0.05, thenDragTo: point(0.3), withVelocity: .slow, thenHoldForDuration: 0.3)
            XCTAssertTrue(backToNow.waitForExistence(timeout: 10), "\(tab): scrolls again")
            app.terminate()
        }
    }

    /// XCUITest waits for scrolling to stop before each tap, so it can't tap a coasting chart. This
    /// turns on its own private switches that skip the wait. If an Xcode update removes them, the test fails.
    private func withoutWaitingForScrolling(_ body: () -> Void) throws {
        let process: AnyClass = try XCTUnwrap(NSClassFromString("XCUIApplicationProcess"))
        let methods = try ["shouldSkipPreEventQuiescence", "shouldSkipPostEventQuiescence"].map {
            try XCTUnwrap(class_getInstanceMethod(process, NSSelectorFromString($0)), "XCUITest has no \($0)")
        }
        let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
        let old = methods.map { method_setImplementation($0, imp_implementationWithBlock(yes)) }
        defer { for (m, imp) in zip(methods, old) { method_setImplementation(m, imp) } }
        body()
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
