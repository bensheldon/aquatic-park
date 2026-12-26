import Foundation

enum ParseError: Error { case shape(String) }

/// Reads the API's JSON, plus helpers for times and series. No networking here, so they're unit-testable.
/// The API fetches and parses each third-party feed (api/app/models/sources); the app only reads the API.
enum Parsers {
    // MARK: - Time

    static func isoTime(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }

    /// NOAA sends numbers as strings ("5.12") for tides and as numbers for currents.
    static func double(_ any: Any?) -> Double? {
        switch any {
        case let n as NSNumber: return n.doubleValue
        case let s as String: return Double(s.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    // MARK: - NOAA

    /// Smooth tide curve (every 10 min) by cosine interpolation between highs and lows.
    static func curveFromHiLo(_ hl: [Event]) -> [Point] {
        var out: [Point] = []
        for i in hl.indices.dropFirst() {
            let a = hl[i - 1], b = hl[i]
            let span = b.t.timeIntervalSince(a.t)
            guard span > 0 else { continue }
            var t = a.t
            while t < b.t {
                let f = (1 - cos(Double.pi * t.timeIntervalSince(a.t) / span)) / 2
                out.append(Point(t: t, v: a.v + (b.v - a.v) * f))
                t += 600
            }
        }
        if let last = hl.last { out.append(Point(t: last.t, v: last.v)) }
        return out
    }

    // MARK: - NWS

    /// The station's temperatures before the first forecast hour, followed by the forecast. The API's
    /// forecast series starts 48 hours back, so past temperatures are usually forecast values too.
    static func mergeTemps(observed: [Point], forecast: [Point]) -> [Point] {
        let first = forecast.first?.t ?? .distantFuture
        return observed.filter { $0.t < first } + forecast
    }

    // MARK: - Webcam

    static let fallbackStreamID = "pIcWHvl_1SE"

    /// Degrees clockwise from north for a 16-point compass name ("NNE" -> 22.5).
    static func compassDegrees(_ name: String) -> Double? {
        let points = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
        guard let i = points.firstIndex(of: name.uppercased()) else { return nil }
        return Double(i) * 22.5
    }

    // MARK: - Formatting

    /// "4:31a"
    static func clock(_ t: Date) -> String {
        clockFormatter.string(from: t).lowercased().replacingOccurrences(of: "m", with: "")
    }

    /// Cached: creating a DateFormatter per label made chart redraws slow.
    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = sfTimeZone
        f.dateFormat = "h:mma"
        return f
    }()

    /// "Sampled today" / "Sampled 3d ago" for a yyyy-MM-dd date.
    static func sampledAgo(_ ymd: String?, now: Date = Date()) -> String? {
        daysAgo(ymd, now: now).map { $0 <= 0 ? "Sampled today" : "Sampled \($0)d ago" }
    }

    /// Whole days in San Francisco since a yyyy-MM-dd date.
    static func daysAgo(_ ymd: String?, now: Date) -> Int? {
        guard let ymd else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = sfTimeZone
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: String(ymd.prefix(10))), let today = f.date(from: f.string(from: now)) else { return nil }
        return Int((today.timeIntervalSince(d) / 86400).rounded())
    }

    /// Wind shows in knots everywhere, the unit used on the water. The API sends mph.
    static func knots(_ mph: Double) -> Int { Int((mph * 0.868976).rounded()) }

    static func interp(_ pts: [Point], at t: Date) -> Double {
        guard let first = pts.first else { return 0 }
        if t <= first.t { return first.v }
        for i in pts.indices.dropFirst() where t <= pts[i].t {
            let a = pts[i - 1], b = pts[i]
            return a.v + (b.v - a.v) * t.timeIntervalSince(a.t) / b.t.timeIntervalSince(a.t)
        }
        return pts.last!.v
    }
}
