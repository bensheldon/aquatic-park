import XCTest

/// The schedule editor's rules from ios/BEHAVIOR.md. These tests never save, so they leave the
/// simulator's own schedules alone.
final class ScheduleEditorUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-startTab", "schedule"]
        app.launch()
        let add = app.buttons["addSwim"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 20))
        add.tap()
        XCTAssertTrue(time.waitForExistence(timeout: 10))
    }

    override func tearDown() {
        app?.terminate()
        app = nil
    }

    var time: XCUIElement { app.datePickers["time"] }
    var date: XCUIElement { app.datePickers["date"] }
    var repeats: XCUIElement { app.switches["repeats"] }
    /// 1 is Sunday, 7 is Saturday.
    func weekday(_ d: Int) -> XCUIElement { app.buttons["weekday\(d)"] }
    var label: XCUIElement { app.textFields["label"] }

    func assertTopToBottom(_ rows: [XCUIElement], file: StaticString = #filePath, line: UInt = #line) {
        for row in rows { XCTAssertTrue(row.waitForExistence(timeout: 5), "\(row)", file: file, line: line) }
        for (upper, lower) in zip(rows, rows.dropFirst()) {
            XCTAssertLessThan(upper.frame.midY, lower.frame.midY, "\(upper) above \(lower)", file: file, line: line)
        }
    }

    func testRepeatsSwitchesBetweenTheDateAndTheWeekdays() {
        // The time is a pill, not a wheel.
        XCTAssertEqual(app.pickerWheels.count, 0)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        assertTopToBottom([label, time, repeats, date])
        XCTAssertFalse(weekday(2).exists)

        repeats.switches.firstMatch.tap()
        assertTopToBottom([label, time, repeats, weekday(2)])
        XCTAssertFalse(date.exists)
        // One row, Monday first, all on the screen, with only the date's weekday selected.
        let days = [2, 3, 4, 5, 6, 7, 1].map(weekday)
        XCTAssertEqual(days.map(\.label), ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"])
        for (left, right) in zip(days, days.dropFirst()) {
            XCTAssertLessThanOrEqual(left.frame.maxX, right.frame.minX + 1)
            XCTAssertEqual(left.frame.midY, right.frame.midY, accuracy: 1)
        }
        XCTAssertTrue(days.allSatisfy(\.isHittable))
        let selected = days.filter(\.isSelected)
        XCTAssertEqual(selected.count, 1)

        // The last selected day stays; with another one selected, it can go.
        let first = selected[0], other = days.first { !$0.isSelected }!
        first.tap()
        XCTAssertTrue(first.isSelected)
        other.tap()
        first.tap()
        XCTAssertTrue(other.isSelected)
        XCTAssertFalse(first.isSelected)

        repeats.switches.firstMatch.tap()
        assertTopToBottom([label, time, repeats, date])
    }

    func testChangingTheTimeUpdatesTheLiveActivityTimes() {
        let atStart = app.switches["atStart"]
        XCTAssertTrue(atStart.waitForExistence(timeout: 5))
        let before = atStart.label
        time.buttons.firstMatch.tap()
        let hour = app.pickerWheels.firstMatch
        XCTAssertTrue(hour.waitForExistence(timeout: 5))
        let shown = (hour.value as? String) ?? ""
        hour.adjust(toPickerWheelValue: shown.hasPrefix("3") ? "5" : "3")
        let changed = expectation(for: NSPredicate(format: "label != %@", before), evaluatedWith: atStart)
        wait(for: [changed], timeout: 5)
    }
}
