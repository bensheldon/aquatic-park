import XCTest
@testable import AquaticPark

/// The watch's complications and its crown (ios/BEHAVIOR.md, "Watch").
final class TideCurrentWindowTests: XCTestCase {
    /// Noon in San Francisco on December 24, 2026.
    let t0 = ISO8601DateFormatter().date(from: "2026-12-24T20:00:00Z")!
    private func at(_ h: Double) -> Date { t0.addingTimeInterval(h * 3600) }

    /// Tide: high at 0 h, low at 6 h. The current turns 1 h after high tide, not with it.
    private var feeds: ParsedFeeds {
        var f = ParsedFeeds()
        f.tideHiLo = stride(from: -24.0, through: 48, by: 6).map { Event(t: at($0), type: Int($0 / 6) % 2 == 0 ? "H" : "L", v: Int($0 / 6) % 2 == 0 ? 6 : -1) }
        f.tide = Parsers.curveFromHiLo(f.tideHiLo!)
        f.current = stride(from: -24.0, through: 48, by: 0.5).map { Point(t: at($0), v: -2 * sin(.pi * ($0 - 1) / 6)) }
        f.currentEvents = stride(from: -23.0, through: 46, by: 3).map { h in
            let v = -2 * sin(.pi * (h - 1) / 6)
            return Event(t: at(h), type: abs(v) < 0.1 ? "slack" : v > 0 ? "flood" : "ebb", v: v)
        }
        return f
    }

    func testTheCurrentTurnsAtItsOwnTimeNotAtHighOrLowTide() {
        let w = TideCurrentWindow(at: at(0), feeds: feeds, style: .ribbon)
        let ebb = w.runs.first { $0.direction == -1 && $0.samples[0].t > at(0) }!
        XCTAssertEqual(ebb.samples.first!.t.timeIntervalSince(at(1)), 0, accuracy: 60, "slack, an hour after high tide")
        XCTAssertEqual(ebb.samples.last!.t.timeIntervalSince(at(7)), 0, accuracy: 60, "slack, an hour after low tide")
        XCTAssertEqual(w.tideEvents.map(\.t), [at(0), at(6)], "the tide isn't moved to meet the current")
    }

    func testTheRibbonPinchesAtEachTurnWithNoGap() {
        let runs = TideCurrentWindow(at: at(0), feeds: feeds, style: .ribbon).runs
        XCTAssertGreaterThan(runs.count, 2)
        for (a, b) in zip(runs, runs.dropFirst()) {
            XCTAssertEqual(a.direction, -b.direction)
            XCTAssertEqual(a.samples.last, b.samples.first)
            XCTAssertEqual(a.samples.last?.current ?? 1, 0, accuracy: 0.001)
        }
    }

    func testBarsAreOnTheClocksHalfHours() {
        let w = TideCurrentWindow(at: at(0) + 7 * 60, feeds: feeds, style: .bars)
        XCTAssertEqual(w.bars.first?.t, at(-2.5))
        XCTAssertEqual(w.bars.count, 30)
        XCTAssertTrue(w.bars.contains { $0.v > 1 } && w.bars.contains { $0.v < -1 })
    }

    func testTheHourLinesAreSanFranciscos() {
        XCTAssertEqual(TideCurrentWindow(at: at(0), feeds: feeds, style: .text).hourLines.map(\.label), ["6a", "12p", "6p", "12a", "6a"])
    }

    func testTimesNeverOverlapOrRunOffAndTheNextOneIsKept() {
        XCTAssertEqual(TideCurrentWindow.place([2, 60, 80, 178], width: 38, total: 180, first: 2), [19, nil, 80, 161])
        XCTAssertEqual(TideCurrentWindow.place([60, 80], width: 38, total: 180), [60, nil])
    }

    func testNothingIsDrawnWhereThereIsNoData() {
        let w = TideCurrentWindow(at: at(100), feeds: feeds, style: .ribbon)
        XCTAssertTrue(w.samples.isEmpty && w.runs.isEmpty && w.bars.isEmpty)
        // Where only the tide is known, there's a curve but no current.
        var f = feeds; f.current = nil
        let tideOnly = TideCurrentWindow(at: at(0), feeds: f, style: .ribbon)
        XCTAssertFalse(tideOnly.samples.isEmpty)
        XCTAssertTrue(tideOnly.runs.isEmpty)
    }

    func testTheTimelineFollowsThePredictionsThenSaysNoData() {
        let now = at(0) + 7 * 60
        let line = WatchMoment.timeline(from: now, feeds: feeds, style: .ribbon)
        XCTAssertEqual(line.count, 50, "as on the iPhone, every 15 minutes for 12 hours, then the end")
        XCTAssertEqual(line.first?.time, now)
        XCTAssertEqual(line.first { $0.time == at(4) }?.glance.kind, "Max ebb")
        XCTAssertEqual(line.first { $0.time == at(10) }?.glance.kind, "Max flood", "right between refreshes")
        XCTAssertEqual(line.last?.time, at(12.25))
        XCTAssertNil(line.last?.glance.current, "an old current could point the wrong way")
        XCTAssertNil(line.last?.glance.tide)
        XCTAssertEqual(WatchMoment.timeline(from: now, feeds: ParsedFeeds(), style: .ribbon).count, 1)
    }

    func testTheCrownFollowsNowAtZeroAndOtherwiseStaysPut() {
        var c = CrownScrub()
        XCTAssertEqual(c.time(now: at(1)), at(1))
        c.turn(to: 2.1, now: at(1))
        XCTAssertTrue(c.traveling)
        XCTAssertEqual(c.time(now: at(1)), at(3), "in quarter hours")
        XCTAssertEqual(c.time(now: at(1.5)), at(3), "it stays while the clock moves")
        c.turn(to: 0.05, now: at(1.5))
        XCTAssertFalse(c.traveling)
        XCTAssertEqual(c.time(now: at(2)), at(2))
    }

    func testTheCrownStopsWhereTheDataEnds() {
        XCTAssertEqual(CrownScrub.range(now: at(0), dataEnd: at(5.4)), -12...5.25)
        XCTAssertEqual(CrownScrub.range(now: at(0), dataEnd: at(90)), -12...48)
        XCTAssertEqual(CrownScrub.range(now: at(0), dataEnd: nil), -12...0)
    }
}
