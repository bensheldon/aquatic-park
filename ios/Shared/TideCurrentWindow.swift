import Foundation

/// The versions of the watch's small round complication, while we choose one. The watch app's last
/// page sets it, and the complication reads it. To choose for good, keep one case and delete the page.
enum SmallStyle: String, CaseIterable, Identifiable {
    /// The tide over the current, with the direction as a word.
    case stack
    /// Both and the next slack's time, inside a gauge of the current: ebb to the left, slack at the
    /// top, flood to the right.
    case gauge
    /// Both, with a small tide curve between them.
    case curve

    static let key = "smallStyle"
    static let standard = SmallStyle.gauge
    static var chosen: SmallStyle { AppGroup.defaults.string(forKey: key).flatMap(SmallStyle.init) ?? standard }

    var id: String { rawValue }
    var name: String {
        switch self { case .stack: "Stack"; case .gauge: "Gauge"; case .curve: "Curve" }
    }
}

/// The tide and the current over one stretch of time, ready to draw: what the watch's wide
/// complication shows. Both use the same times, exactly as NOAA predicts them. The current turns
/// at its own time, not at high or low tide, and the chart must show that.
struct TideCurrentWindow: Equatable {
    /// The tide height at one time.
    struct Sample: Equatable {
        var t: Date
        var tide: Double
    }

    /// The current at one time, for the bars.
    struct Bar: Equatable {
        var t: Date
        /// Knots: positive floods, negative ebbs.
        var v: Double
    }

    var time: Date
    var start: Date, end: Date
    /// Every 10 minutes.
    var samples: [Sample] = []
    /// Every half hour, on the clock.
    var bars: [Bar] = []
    /// The highs and lows.
    var tideEvents: [Event] = []
    /// The slacks and the peaks.
    var currentEvents: [Event] = []
    /// The fastest current in all the data, so a speed looks the same at any time.
    var fastest: Double

    static let barStep: TimeInterval = 1800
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
        // On the clock's half hours, so the bars move with the time instead of changing height.
        var t = Self.next(start, every: Self.barStep)
        while t <= end {
            if let v = value(current, t) { bars.append(Bar(t: t, v: v)) }
            t += Self.barStep
        }
        tideEvents = (f.tideHiLo ?? []).filter { $0.t >= start && $0.t <= end }
        currentEvents = (f.currentEvents ?? []).filter { $0.t >= start && $0.t <= end }
    }

    /// The fastest predicted current in the data, at least 1 kt.
    static func fastest(_ f: ParsedFeeds) -> Double { max(1, (f.current ?? []).map { abs($0.v) }.max() ?? 1) }

    private static func next(_ t: Date, every step: TimeInterval) -> Date {
        Date(timeIntervalSinceReferenceDate: (t.timeIntervalSinceReferenceDate / step).rounded(.up) * step)
    }

    /// The tide height at `t`, for placing marks on the curve.
    func tide(at t: Date) -> Double { Parsers.interp(samples.map { Point(t: $0.t, v: $0.tide) }, at: t) }
}

/// Everything the watch's complications show at one time.
struct WatchMoment: Equatable {
    var time: Date
    var glance: Glance
    var chart: TideCurrentWindow
    /// The next slack after `time`, for the small complication.
    var nextSlack: Date?

    init(at time: Date, feeds: ParsedFeeds) {
        self.time = time
        glance = Glance(at: time, feeds: feeds)
        chart = TideCurrentWindow(at: time, feeds: feeds)
        nextSlack = feeds.currentEvents?.first { $0.type == "slack" && $0.t > time }?.t
    }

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

    mutating func turn(to h: Double, now: Date) {
        let snapped = (h / Self.step).rounded() * Self.step
        if snapped == 0 { anchor = nil } else if anchor == nil { anchor = now }
        hours = snapped
    }

    var traveling: Bool { anchor != nil }

    func time(now: Date) -> Date { anchor.map { $0 + hours * 3600 } ?? now }

    /// How far the crown can turn: 12 hours back, and ahead to where the current's data ends, at most 48.
    static func range(now: Date, dataEnd: Date?) -> ClosedRange<Double> {
        let ahead = dataEnd.map { ($0.timeIntervalSince(now) / 3600 / step).rounded(.down) * step } ?? 0
        return -12...min(48, max(0, ahead))
    }
}
