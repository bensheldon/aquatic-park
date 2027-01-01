import Foundation

/// The forecast's wind gusts beside its wind speed, both in the API's mph.
enum WindGust {
    /// Text mentions a gust only when it's at least this many knots above the wind.
    static let worthSaying = 5
    /// The forecast is hourly. Across a longer gap, nothing is made up.
    private static let step: TimeInterval = 3600

    /// The gust at a time in whole knots, if it's worth saying. Compares the rounded speeds, because
    /// those are the ones people see.
    static func knots(_ gusts: [Point], wind: [Point], at time: Date) -> Int? {
        guard let gust = value(gusts, at: time), let wind = value(wind, at: time) else { return nil }
        let kt = Parsers.knots(gust)
        return kt - Parsers.knots(wind) >= worthSaying ? kt : nil
    }

    /// An hour of the chart's band, from the wind up to the gust.
    struct Hour: Equatable { var t: Date, wind: Double, gust: Double }

    /// The chart's bands: one for each stretch of hours that have both a wind and a gust.
    static func bands(_ gusts: [Point], wind: [Point]) -> [[Hour]] {
        let winds = Dictionary(wind.map { ($0.t, $0.v) }, uniquingKeysWith: { $1 })
        var bands: [[Hour]] = []
        for g in gusts {
            guard let w = winds[g.t] else { continue }
            let hour = Hour(t: g.t, wind: w, gust: max(w, g.v))
            if let last = bands.last?.last, g.t.timeIntervalSince(last.t) <= step { bands[bands.count - 1].append(hour) } else { bands.append([hour]) }
        }
        return bands.filter { $0.count > 1 }
    }

    /// The top of the chart's wind scale, in mph. It covers everything loaded, not only the hours in
    /// view, so the lines don't jump while the chart scrolls.
    static func chartTop(wind: [Point], gusts: [Point]) -> Double {
        max(15, ((wind + gusts).map(\.v).max() ?? 0) * 1.15)
    }

    private static func value(_ pts: [Point], at time: Date) -> Double? {
        guard let i = pts.firstIndex(where: { $0.t >= time }) else { return nil }
        if pts[i].t == time { return pts[i].v }
        guard i > 0, pts[i].t.timeIntervalSince(pts[i - 1].t) <= step else { return nil }
        return Parsers.interp([pts[i - 1], pts[i]], at: time)
    }
}
