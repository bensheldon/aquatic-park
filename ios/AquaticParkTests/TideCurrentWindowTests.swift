import XCTest
@testable import AquaticPark

/// The watch's complications and its crown.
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
        let w = TideCurrentWindow(at: at(0), feeds: feeds)
        let ebb = w.bristles.filter { $0.v < -0.1 }
        XCTAssertEqual(ebb.first?.t, at(1.5), "slack is at 1 h, an hour after high tide")
        XCTAssertEqual(ebb.last?.t, at(6.5), "slack is at 7 h, an hour after low tide")
        XCTAssertEqual(w.samples.min { $0.tide < $1.tide }?.t, at(6), "the tide isn't moved to meet the current")
    }

    func testBristlesAreOnTheClocksHalfHours() {
        let w = TideCurrentWindow(at: at(0) + 7 * 60, feeds: feeds)
        XCTAssertEqual(w.bristles.first?.t, at(-2.5))
        XCTAssertEqual(w.bristles.count, 30)
        XCTAssertTrue(w.bristles.contains { $0.v > 1 } && w.bristles.contains { $0.v < -1 })
    }

    func testEveryBristleStaysInsideTheChart() {
        for h in stride(from: 0.0, to: 24, by: 0.5) {
            let w = TideCurrentWindow(at: at(h), feeds: feeds), height = 34.0, gap = 4.0
            let (top, bottom, longest) = w.fit(height: height, gap: gap)
            XCTAssertGreaterThan(bottom - top, 9, "the tide still rises and falls, at \(h) h")
            let lo = w.samples.map(\.tide).min()!, hi = w.samples.map(\.tide).max()!
            for b in w.bristles {
                let y = bottom - (w.tide(at: b.t) - lo) / (hi - lo) * (bottom - top)
                let end = y - (b.v > 0 ? 1 : -1) * (gap + abs(b.v) / w.fastest * longest)
                XCTAssertTrue((-0.5...height + 0.5).contains(end), "\(end) at \(h) h")
            }
        }
    }

    func testZeroFeetShowsWhetherTheLowIsAboveOrBelowIt() {
        for low in [-1.9, 0.5, 2.6] {
            var f = feeds
            f.tideHiLo = f.tideHiLo!.map { Event(t: $0.t, type: $0.type, v: $0.type == "L" ? low : 6) }
            f.tide = Parsers.curveFromHiLo(f.tideHiLo!)
            for h in stride(from: 0.0, to: 24, by: 0.5) {
                let w = TideCurrentWindow(at: at(h), feeds: f)
                let lo = w.samples.map(\.tide).min()!, hi = w.samples.map(\.tide).max()!
                // The chart's height on a small watch, and on a larger one.
                for height in [20.0, 34] {
                    let (top, bottom, _) = w.fit(height: height, gap: 4)
                    XCTAssertGreaterThan(bottom - top, 0, "the tide still rises and falls, with a low of \(low) at \(h) h")
                    let zero = bottom + lo / (hi - lo) * (bottom - top)
                    XCTAssertTrue((0.5...height - 0.5).contains(zero), "\(zero) of \(height), with a low of \(low) at \(h) h")
                }
            }
        }
    }

    func testTheNextSlackAndMaxComeInOrderAndNeverRepeatNow() {
        func next(_ h: Double) -> [Date] { WatchMoment(at: at(h), feeds: feeds).upcoming.map(\.t) }
        XCTAssertEqual(next(0), [at(1), at(4)], "slack, then max ebb")
        XCTAssertEqual(next(2), [at(4), at(7)], "max ebb, then slack")
        XCTAssertEqual(WatchMoment(at: at(3.95), feeds: feeds).glance.kind, "Max ebb")
        XCTAssertEqual(next(3.95), [at(7), at(10)], "it's max ebb now, so the next max is the flood")
        XCTAssertEqual(WatchMoment(at: at(0.99), feeds: feeds).glance.kind, "Slack")
        XCTAssertEqual(next(0.99), [at(4), at(7)], "it's slack now, so the next slack is the one after the ebb")
        XCTAssertEqual(WatchMoment(at: at(2), feeds: feeds).upcoming.map(WatchMoment.name), ["Max ebb 2.0 kt", "Slack"])
    }

    func testAnEventIsOneColorAndSlackIsNeither() {
        XCTAssertEqual(WatchMoment(at: at(0), feeds: feeds).upcoming.map(\.color), [Palette.primary, Palette.ebb], "slack, then max ebb")
        XCTAssertEqual(WatchMoment(at: at(8), feeds: feeds).upcoming.map(\.color), [Palette.flood, Palette.primary], "max flood, then slack")
    }

    func testTheKindIsLowercaseAfterTheSpeed() {
        func now(_ h: Double) -> String { WatchMoment(at: at(h), feeds: feeds).glance.nowText }
        XCTAssertEqual(now(2), "1.0 kt building ebb")
        XCTAssertEqual(now(4), "2.0 kt max ebb")
        XCTAssertEqual(now(12), "1.0 kt dying flood")
        XCTAssertEqual(now(0.99), "Slack", "on its own, it starts the line")
    }

    func testTheSecondPageListsTheAQILastAndOnlyWhereItsCovered() {
        var g = Glance.sample
        func rows(ahead: Bool = false) -> [WatchRow] { g.watchRows(ahead: ahead, fahrenheit: true) }
        XCTAssertEqual(rows().map(\.label), ["Water", "Quality", "Air", "Wind", "AQI"])
        XCTAssertEqual(rows().last, WatchRow(label: "AQI", value: "38", dot: Palette.aqi(.good), symbol: QualitySymbol.air))
        XCTAssertEqual(rows(ahead: true)[0].value, "Forecast 56.5°F")
        XCTAssertEqual(rows(ahead: true)[3].value?.hasPrefix("12 kt"), true)
        g.warning = .posted
        XCTAssertEqual(rows()[1], WatchRow(label: "Beach", value: "Unsafe · today", dot: Palette.amber, symbol: QualitySymbol.water), "the sample is hidden")
        g.warning = .closed
        XCTAssertEqual(rows()[1], WatchRow(label: "Beach", value: "Closed · today", dot: Palette.red), "a closed beach keeps its circle")
        g.aqi = nil
        XCTAssertEqual(rows().map(\.label), ["Water", "Beach", "Air", "Wind"])
    }

    func testNothingIsDrawnWhereThereIsNoData() {
        let w = TideCurrentWindow(at: at(100), feeds: feeds)
        XCTAssertTrue(w.samples.isEmpty && w.bristles.isEmpty)
        // Where only the tide is known, there's a curve but no current.
        var f = feeds; f.current = nil
        let tideOnly = TideCurrentWindow(at: at(0), feeds: f)
        XCTAssertFalse(tideOnly.samples.isEmpty)
        XCTAssertTrue(tideOnly.bristles.isEmpty)
    }

    func testTheTimelineFollowsThePredictionsThenSaysNoData() {
        let now = at(0) + 7 * 60
        let line = WatchMoment.timeline(from: now, feeds: feeds)
        XCTAssertEqual(line.count, 50, "as on the iPhone, every 15 minutes for 12 hours, then the end")
        XCTAssertEqual(line.first?.time, now)
        XCTAssertEqual(line.first { $0.time == at(4) }?.glance.kind, "Max ebb")
        XCTAssertEqual(line.first { $0.time == at(10) }?.glance.kind, "Max flood", "right between refreshes")
        XCTAssertEqual(line.last?.time, at(12.25))
        XCTAssertNil(line.last?.glance.current, "an old current could point the wrong way")
        XCTAssertNil(line.last?.glance.tide)
        XCTAssertEqual(WatchMoment.timeline(from: now, feeds: ParsedFeeds()).count, 1)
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

    func testBackToNowIgnoresACrownThatIsStillMoving() {
        let now = Date(timeIntervalSince1970: 1_781_800_000)
        for direction in [1.0, -1.0] {
            var s = CrownScrub()
            s.turn(to: 11 * direction, now: now, at: now)
            s.backToNow(at: now + 0.1)
            for i in 1...5 { XCTAssertFalse(s.turn(to: (11 + Double(i) / 4) * direction, now: now, at: now + 0.1 + Double(i) * 0.1)) }
            XCTAssertFalse(s.traveling)
            XCTAssertEqual(s.time(now: now + 60), now + 60)
            // Once it has been still, the next turn counts.
            XCTAssertTrue(s.turn(to: 0.5 * direction, now: now, at: now + 0.9))
            XCTAssertEqual(s.hours, 0.5 * direction)
        }
        // Someone who starts to turn it again at once isn't ignored for long.
        var s = CrownScrub()
        s.backToNow(at: now)
        for i in 1...9 { s.turn(to: 1, now: now, at: now + Double(i) * 0.1) }
        XCTAssertFalse(s.traveling)
        XCTAssertTrue(s.turn(to: 1, now: now, at: now + 1.01))
        XCTAssertTrue(s.traveling)
    }

    func testTheCrownStopsWhereTheDataEnds() {
        XCTAssertEqual(CrownScrub.range(now: at(0), dataEnd: at(5.4)), -12...5.25)
        XCTAssertEqual(CrownScrub.range(now: at(0), dataEnd: at(90)), -12...48)
        XCTAssertEqual(CrownScrub.range(now: at(0), dataEnd: nil), -12...0)
    }
}
