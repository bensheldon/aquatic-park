import XCTest
@testable import AquaticPark

/// The current tab's arrow tilt (ios/BEHAVIOR.md, "Tabs").
final class CurrentTiltTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ h: Double) -> Date { t0.addingTimeInterval(h * 3600) }
    // Slack at 0 h, max flood at 2 h (an early peak), slack at 6 h.
    private var events: [Event] { [Event(t: at(0), type: "slack", v: 0), Event(t: at(2), type: "flood", v: 2), Event(t: at(6), type: "slack", v: 0)] }

    func testLevelAtSlackAndAtThePeak() {
        XCTAssertEqual(CurrentTilt.degrees(at: at(0.001), events: events), 0, accuracy: 0.1)
        XCTAssertEqual(CurrentTilt.degrees(at: at(1.999), events: events), 0, accuracy: 0.1)
        XCTAssertEqual(CurrentTilt.degrees(at: at(5.999), events: events), 0, accuracy: 0.1)
    }

    func testTipsUpWhileBuildingAndDownWhileSlowing() {
        XCTAssertEqual(CurrentTilt.degrees(at: at(1), events: events), 45, accuracy: 0.1, "halfway to the peak")
        XCTAssertEqual(CurrentTilt.degrees(at: at(4), events: events), -45, accuracy: 0.1, "halfway to slack")
        XCTAssertGreaterThan(CurrentTilt.degrees(at: at(0.3), events: events), 0, "just turned: slightly up")
        XCTAssertLessThan(CurrentTilt.degrees(at: at(5.7), events: events), 0, "near slack: slightly down")
    }

    func testTheShaftIsFullAtThePeakAndShortNearSlack() {
        XCTAssertEqual(CurrentTilt.length(speed: 2, at: at(1.99), events: events), 1, accuracy: 0.001, "at the 2 kt peak")
        XCTAssertEqual(CurrentTilt.length(speed: 1, at: at(4), events: events), 0.65, accuracy: 0.001, "half the peak's speed")
        XCTAssertEqual(CurrentTilt.length(speed: 0, at: at(5.99), events: events), 0.3, accuracy: 0.001, "never shorter than 30%")
    }

    func testBuildingBeforeThePeakDyingAfter() {
        XCTAssertEqual(CurrentTilt.trend(at: at(1), events: events), "Building")
        XCTAssertEqual(CurrentTilt.trend(at: at(4), events: events), "Dying")
        XCTAssertNil(CurrentTilt.trend(at: at(1), events: []))
    }

    func testMaxWithinFivePercentOfThePeak() {
        // The flood peaks at 2 kt at 2 h.
        XCTAssertEqual(CurrentTilt.kind(speed: 1, at: at(1), events: events), "Building flood")
        XCTAssertEqual(CurrentTilt.kind(speed: 1.95, at: at(1.8), events: events), "Max flood")
        XCTAssertEqual(CurrentTilt.kind(speed: 1.92, at: at(2.3), events: events), "Max flood")
        XCTAssertEqual(CurrentTilt.kind(speed: 1.5, at: at(3), events: events), "Dying flood")
    }

    func testTheFirstAndLastStretchesHaveAKindToo() {
        // Before the first event (a slack), the current is dying toward it; after the last (a
        // slack), it's building toward the next peak. Only one event is known on each side.
        XCTAssertEqual(CurrentTilt.kind(speed: -0.5, at: at(-1), events: events), "Dying ebb")
        XCTAssertEqual(CurrentTilt.kind(speed: 0.5, at: at(7), events: events), "Building flood")
        XCTAssertLessThan(CurrentTilt.degrees(at: at(-1), events: events), 0, "dying: tipped down")
        XCTAssertGreaterThan(CurrentTilt.degrees(at: at(7), events: events), 0, "building: tipped up")
        // More than one typical gap (3 h here) beyond the data's events, as at the very start of
        // the curve, which begins before the first event.
        XCTAssertNotNil(CurrentTilt.kind(speed: 0.5, at: at(-4), events: events), "well before the first event")
        XCTAssertNotNil(CurrentTilt.kind(speed: 0.5, at: at(10), events: events), "well after the last event")
    }

    func testLevelWithoutEvents() {
        XCTAssertEqual(CurrentTilt.degrees(at: at(1), events: []), 0)
    }

    func testTheKindIsLowercaseAfterTheSpeed() {
        XCTAssertEqual(CurrentTilt.kindAfterSpeed(1, at: at(1), events: events), "building flood")
        XCTAssertEqual(CurrentTilt.kindAfterSpeed(1.95, at: at(1.8), events: events), "max flood")
        XCTAssertEqual(CurrentTilt.kindAfterSpeed(-0.5, at: at(-1), events: events), "dying ebb")
        XCTAssertEqual(CurrentTilt.kindAfterSpeed(0.04, at: at(1), events: events), "slack")
        XCTAssertEqual(CurrentTilt.kindAfterSpeed(-1, at: at(1), events: []), "ebb", "without events")
        XCTAssertEqual(CurrentTilt.stationKind(knots: 1, flood: true), "flood")
        XCTAssertEqual(CurrentTilt.stationKind(knots: 1, flood: false), "ebb")
        XCTAssertEqual(CurrentTilt.stationKind(knots: 0.1, flood: true), "slack")
    }
}
