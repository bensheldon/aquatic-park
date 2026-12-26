import SwiftUI

/// The tide and the current over one stretch of time, ready to draw: what the watch's wide
/// complication shows. Both use the same times, exactly as NOAA predicts them. The current turns
/// at its own time, not at high or low tide, and the chart must show that.
struct TideCurrentWindow: Equatable {
    /// The tide height at one time.
    struct Sample: Equatable {
        var t: Date
        var tide: Double
    }

    /// The current at one time, drawn as one bristle: up from the tide line for flood, down for ebb.
    struct Bristle: Equatable {
        var t: Date
        /// Knots: positive floods, negative ebbs.
        var v: Double
    }

    var time: Date
    var start: Date, end: Date
    /// Every 10 minutes.
    var samples: [Sample] = []
    /// The current, to an hour past both ends.
    var current: [Point] = []
    /// Every half hour, on the clock.
    var bristles: [Bristle] = []
    /// The fastest current in all the data, so a speed looks the same at any time.
    var fastest: Double

    static let bristleStep: TimeInterval = 1800
    /// Hours shown before and after now.
    static let hours = (before: 3.0, after: 12.0)

    init(at time: Date, feeds f: ParsedFeeds) {
        self.time = time
        let start = time - Self.hours.before * 3600, end = time + Self.hours.after * 3600
        self.start = start; self.end = end
        fastest = Self.fastest(f)
        // Only the points around the window, so each lookup is short.
        func near(_ pts: [Point]?) -> [Point] { (pts ?? []).filter { $0.t >= start - 3600 && $0.t <= end + 3600 } }
        let tide = near(f.tide), current = near(f.current)
        func value(_ pts: [Point], _ t: Date) -> Double? {
            guard let a = pts.first, let b = pts.last, t >= a.t, t <= b.t else { return nil }
            return Parsers.interp(pts, at: t)
        }
        let step: TimeInterval = 600
        for i in 0...Int((end.timeIntervalSince(start) / step).rounded(.down)) {
            let t = start + Double(i) * step
            if let h = value(tide, t) { samples.append(Sample(t: t, tide: h)) }
        }
        self.current = current
        // On the clock's half hours, so the bristles move with the time instead of changing length.
        var t = Self.next(start, every: Self.bristleStep)
        while t <= end {
            if let v = value(current, t) { bristles.append(Bristle(t: t, v: v)) }
            t += Self.bristleStep
        }
    }

    /// The fastest predicted current in the data, at least 1 kt.
    static func fastest(_ f: ParsedFeeds) -> Double { max(1, (f.current ?? []).map { abs($0.v) }.max() ?? 1) }

    private static func next(_ t: Date, every step: TimeInterval) -> Date {
        Date(timeIntervalSinceReferenceDate: (t.timeIntervalSinceReferenceDate / step).rounded(.up) * step)
    }

    /// The tide height at `t`, for placing marks on the curve.
    func tide(at t: Date) -> Double { Parsers.interp(samples.map { Point(t: $0.t, v: $0.tide) }, at: t) }

    /// Where the highest and lowest tide go in a chart `height` tall, and how long the fastest
    /// current's bristle is. The tide goes as far up and down as it can while every bristle stays
    /// inside. In a short chart the bristles get shorter, so the tide doesn't look flat. `gap` is
    /// the space from the tide line to a bristle's start, with its round end.
    func fit(height: Double, gap: Double) -> (top: Double, bottom: Double, longest: Double) {
        var part = 0.34, best = fit(height: height, longest: part * height, gap: gap)
        while best.bottom - best.top < 0.3 * height, part > 0.18 {
            part -= 0.02
            best = fit(height: height, longest: part * height, gap: gap)
        }
        return (best.top, best.bottom, part * height)
    }

    private func fit(height: Double, longest: Double, gap: Double) -> (top: Double, bottom: Double) {
        guard let lo = samples.map(\.tide).min(), let hi = samples.map(\.tide).max(), hi > lo else { return (height / 2, height / 2) }
        let room = samples.map { s in
            let v = current.isEmpty ? 0 : Parsers.interp(current, at: s.t) / fastest * longest
            // Without a bristle on a side, there's still the marker's dot.
            return (down: (hi - s.tide) / (hi - lo), above: max(v, 0) + gap, below: max(-v, 0) + gap)
        }
        var range = height, top = height / 2
        while range > 0 {
            top = room.map { $0.above - $0.down * range }.max() ?? 0
            if room.allSatisfy({ top + $0.down * range + $0.below <= height }) { break }
            range -= 0.5
        }
        return (top, top + max(range, 0))
    }
}

/// Everything the watch's complications show at one time.
struct WatchMoment: Equatable {
    var time: Date
    var glance: Glance
    var chart: TideCurrentWindow
    /// The next slack and the next max, in the order they come.
    var upcoming: [Event] = []

    init(at time: Date, feeds: ParsedFeeds) {
        self.time = time
        glance = Glance(at: time, feeds: feeds)
        chart = TideCurrentWindow(at: time, feeds: feeds)
        upcoming = Self.upcoming(after: time, kind: glance.kind, events: feeds.currentEvents ?? [])
    }

    /// The next slack and the next max after `time`. While it's slack or max now, that one is
    /// already shown, so it's the one after it.
    static func upcoming(after time: Date, kind: String?, events: [Event]) -> [Event] {
        let later = events.filter { $0.t > time }.sorted { $0.t < $1.t }
        var slack = later.first { $0.type == "slack" }, max = later.first { $0.type != "slack" }
        if kind == "Slack", let m = max { slack = later.first { $0.type == "slack" && $0.t > m.t } }
        else if kind?.hasPrefix("Max") == true, let s = slack { max = later.first { $0.type != "slack" && $0.t > s.t } }
        return [slack, max].compactMap { $0 }.sorted { $0.t < $1.t }
    }

    /// What VoiceOver says for the wide complication: "Building ebb at 2.0 kt, Max ebb 2.7 kt at 2:49 pm, Slack at 7:30 pm".
    var spoken: String {
        guard let speed = glance.speedText else { return "No current data" }
        return ([glance.direction == 0 ? "Slack" : "\(glance.kind ?? "") at \(speed)"] + upcoming.map { "\(Self.name($0)) at \(Glance.clock($0.t))" }).joined(separator: ", ")
    }

    /// "Max ebb 2.7 kt" or "Slack".
    static func name(_ e: Event) -> String { Glance.name(e) + (e.type == "slack" ? "" : String(format: " %.1f kt", abs(e.v))) }

    /// The complications' timeline: the widgets' times, then one last moment with no data. A
    /// complication keeps showing its last entry until it's reloaded, and an old current could
    /// point the wrong way, so after that it says it has no data.
    static func timeline(from now: Date, feeds: ParsedFeeds) -> [WatchMoment] {
        guard feeds.current != nil else { return [WatchMoment(at: now, feeds: feeds)] }
        let dates = Glance.entryDates(from: now, until: feeds.current?.last?.t)
        return dates.map { WatchMoment(at: $0, feeds: feeds) }
            + [WatchMoment(at: dates.last! + 15 * 60, feeds: ParsedFeeds())]
    }
}

/// The time the Digital Crown has turned to, in the watch app. At 0 it follows the clock. Turned
/// away, it stays at the time picked, however long the app is open (the same rule as `Scrub`).
struct CrownScrub: Equatable {
    /// How far the crown is from now, in hours.
    private(set) var hours: Double = 0
    /// Now, when the crown left 0.
    private var anchor: Date?

    static let step = 0.25

    /// After Back to now, the crown can keep moving for a moment, which would put the old time back.
    /// It's ignored until it has been still for `still` seconds, and for at most `longest`.
    static let still: TimeInterval = 0.25, longest: TimeInterval = 1
    private var ignoring: (since: Date, last: Date)?

    /// `at` is the real time.
    mutating func backToNow(at: Date = Date()) {
        hours = 0; anchor = nil
        ignoring = (at, at)
    }

    /// False if the turn was left over from before Back to now, so the crown should go back to 0.
    @discardableResult mutating func turn(to h: Double, now: Date, at: Date = Date()) -> Bool {
        if let i = ignoring {
            if at.timeIntervalSince(i.last) < Self.still, at.timeIntervalSince(i.since) < Self.longest {
                ignoring?.last = at
                return false
            }
            ignoring = nil
        }
        let snapped = (h / Self.step).rounded() * Self.step
        if snapped == 0 { anchor = nil } else if anchor == nil { anchor = now }
        hours = snapped
        return true
    }

    static func == (a: CrownScrub, b: CrownScrub) -> Bool { a.hours == b.hours && a.anchor == b.anchor }

    var traveling: Bool { anchor != nil }

    func time(now: Date) -> Date { anchor.map { $0 + hours * 3600 } ?? now }

    /// How far the crown can turn: 12 hours back, and ahead to where the current's data ends, at most 48.
    static func range(now: Date, dataEnd: Date?) -> ClosedRange<Double> {
        let ahead = dataEnd.map { ($0.timeIntervalSince(now) / 3600 / step).rounded(.down) * step } ?? 0
        return -12...min(48, max(0, ahead))
    }
}

/// A line on the watch app's second page: "Water 58.6°F".
struct WatchRow: Equatable {
    var label: String
    /// Nil where the data doesn't cover the time.
    var value: String?
    /// The status color, on a circle before the value, or on the symbol if there is one.
    var dot: Color?
    var symbol: String?
}

extension Glance {
    /// The watch app's second page. Temperatures still `ahead` say "Forecast", as on the iPhone.
    func watchRows(ahead: Bool, fahrenheit: Bool) -> [WatchRow] {
        let forecast = ahead ? "Forecast " : ""
        var rows = [WatchRow(label: "Water", value: waterTempF.map { forecast + Temperature.degrees($0, digits: 1, fahrenheit: fahrenheit) })]
        // A beach warning takes the place of the last sample, which may have passed.
        if let warning { rows.append(WatchRow(label: "Beach", value: beach.shortText(), dot: qualityColor, symbol: warning.symbol)) }
        else { rows.append(WatchRow(label: "Quality", value: qualityText, dot: qualityColor, symbol: QualitySymbol.water)) }
        rows.append(WatchRow(label: "Air", value: airTempF.map { forecast + Temperature.degrees($0, fahrenheit: fahrenheit) }))
        rows.append(WatchRow(label: "Wind", value: windKt.map { kt in ["\(kt) kt", windFrom, windArrow].compactMap { $0 }.joined(separator: " ") }))
        // Left out where there's no forecast for the time, as in the iPhone app.
        if let aqi { rows.append(WatchRow(label: "AQI", value: "\(aqi)", dot: aqiColor, symbol: QualitySymbol.air)) }
        return rows
    }
}
