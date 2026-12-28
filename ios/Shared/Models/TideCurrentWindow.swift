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
    /// inside and 0 ft shows. In a short chart the bristles get shorter, so the tide doesn't look flat. `gap` is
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
        var room = samples.map { s in
            let v = current.isEmpty ? 0 : Parsers.interp(current, at: s.t) / fastest * longest
            // Without a bristle on a side, there's still the marker's dot.
            return (down: (hi - s.tide) / (hi - lo), above: max(v, 0) + gap, below: max(-v, 0) + gap)
        }
        // The line at 0 ft, which can be above or below all of the curve.
        room.append((down: hi / (hi - lo), above: 1, below: 1))
        var range = height, top = height / 2
        while range > 0 {
            top = room.map { $0.above - $0.down * range }.max() ?? 0
            if room.allSatisfy({ top + $0.down * range + $0.below <= height }) { break }
            range -= 0.5
        }
        return (top, top + max(range, 0))
    }
}
