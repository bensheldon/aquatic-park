import Foundation

/// All feed times are San Francisco local.
let sfTimeZone = TimeZone(identifier: "America/Los_Angeles")!

struct Point: Equatable {
    var t: Date
    var v: Double
}

struct Event: Equatable {
    var t: Date
    /// Tides: "H" / "L". Currents: "flood" / "ebb" / "slack".
    var type: String
    var v: Double
}

struct HourForecast: Equatable {
    var t: Date
    var temp: Int
    /// The direction and speed in knots, e.g. "WNW 13".
    var wind: String
    var sky: String
}

struct CitySample: Equatable {
    /// Raw value, e.g. "31" or "<10".
    var value: String
    /// yyyy-MM-dd
    var date: String
    var over: Bool
}

/// The EPA's US Air Quality Index categories.
enum AirQualityCategory: Equatable {
    case good, moderate, sensitive, unhealthy, veryUnhealthy, hazardous

    init(aqi: Double) {
        switch aqi {
        case ..<51: self = .good
        case ..<101: self = .moderate
        case ..<151: self = .sensitive
        case ..<201: self = .unhealthy
        case ..<301: self = .veryUnhealthy
        default: self = .hazardous
        }
    }

    var name: String {
        switch self {
        case .good: "Good"
        case .moderate: "Moderate"
        case .sensitive: "Unhealthy for sensitive groups"
        case .unhealthy: "Unhealthy"
        case .veryUnhealthy: "Very unhealthy"
        case .hazardous: "Hazardous"
        }
    }
}

/// A water quality sample drawn as a colored strip along the bottom of the water temperature chart:
/// its color from the sample day until the next sample, fading as the result gets older.
struct QualityBand: Equatable {
    var start: Date
    var end: Date
    var over: Bool

    /// A result is fully colored on its sample day and fades over this long, to `minOpacity`.
    static let fadeAfter: TimeInterval = 7 * 86400
    static let maxOpacity = 1.0
    static let minOpacity = 0.25

    /// The strip's opacity at a time `age` after its sample day.
    static func opacity(age: TimeInterval) -> Double {
        guard age >= 0 else { return 0 }
        return minOpacity + (maxOpacity - minOpacity) * max(0, 1 - age / fadeAfter)
    }

    /// The newest sample taken on or before `time` (its sample day has started in San Francisco).
    static func sample(_ samples: [CitySample], at time: Date) -> CitySample? {
        let f = DateFormatter()
        f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return samples.filter { s in f.date(from: String(s.date.prefix(10))).map { $0 <= time } ?? false }.max { $0.date < $1.date }
    }

    /// One band per sample, from the start of its sample day in San Francisco to the next sample's
    /// (the newest runs to `until`).
    static func bands(_ samples: [CitySample], until: Date) -> [QualityBand] {
        let f = DateFormatter()
        f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        let dated = samples.compactMap { s in f.date(from: String(s.date.prefix(10))).map { ($0, s.over) } }.sorted { $0.0 < $1.0 }
        return dated.enumerated().map { i, d in
            QualityBand(start: d.0, end: i + 1 < dated.count ? dated[i + 1].0 : max(until, d.0), over: d.1)
        }
    }
}

struct SurfriderSample: Equatable {
    var value: Double?
    var date: String?
    var over: Bool
    var caution: Bool
    var stale: Bool
}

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

// MARK: - The Aquatic Park API (api/build.rb → v1/latest.json)

extension ParsedFeeds {
    /// Reads the published API. Every section is optional: a missing or unknown section leaves
    /// the app's previous data in place, so an older API never breaks a newer app.
    init(api data: Data) throws {
        self.init()
        guard let o = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ParseError.shape("not an object") }
        func points(_ any: Any?) -> [Point]? {
            (any as? [[String: Any]])?.compactMap { p in
                guard let ts = p["t"] as? String, let t = Parsers.isoTime(ts), let v = Parsers.double(p["v"]) else { return nil }
                return Point(t: t, v: v)
            }
        }
        func events(_ any: Any?) -> [Event]? {
            (any as? [[String: Any]])?.compactMap { p in
                guard let ts = p["t"] as? String, let t = Parsers.isoTime(ts), let type = p["type"] as? String,
                      let v = Parsers.double(p["v"]) else { return nil }
                return Event(t: t, type: type, v: v)
            }
        }
        if let t = o["tide"] as? [String: Any], let hl = events(t["hilo"]), !hl.isEmpty {
            tideHiLo = hl
            self.tide = Parsers.curveFromHiLo(hl)
        }
        if let cur = o["current"] as? [String: Any] {
            current = points(cur["curve"])
            currentEvents = events(cur["events"])
        }
        if let w = o["weather"] as? [String: Any] {
            hours = (w["hourly"] as? [[String: Any]])?.compactMap { p in
                guard let ts = p["t"] as? String, let t = Parsers.isoTime(ts), let temp = Parsers.double(p["temp"]) else { return nil }
                let dir = p["windDir"] as? String ?? "", kt = Parsers.double(p["windMph"]).map { String(Parsers.knots($0)) } ?? ""
                return HourForecast(t: t, temp: Int(temp.rounded()), wind: "\(dir) \(kt)".trimmingCharacters(in: .whitespaces),
                                    sky: p["sky"] as? String ?? "")
            }
            if let forecast = points(w["temperatureF"]) {
                tempF = Parsers.mergeTemps(observed: points(w["observedF"]) ?? [], forecast: forecast)
            }
            rainPct = points(w["rainChance"])
            windMph = points(w["windMph"])
            skyCover = points(w["skyCover"])
            airQuality = points(w["airQuality"])
        }
        if let q = o["quality"] as? [String: Any] {
            let status = q["cityStatus"] as? [String: Any]
            cityStatus = status?["status"] as? String
            cityStatusDate = status?["date"] as? String
            if let c = q["citySample"] as? [String: Any], let value = c["value"] as? String {
                citySample = CitySample(value: value, date: c["date"] as? String ?? "", over: c["over"] as? Bool ?? false)
            }
            citySamples = (q["citySamples"] as? [[String: Any]])?.compactMap { c in
                guard let value = c["value"] as? String, let date = c["date"] as? String else { return nil }
                return CitySample(value: value, date: date, over: c["over"] as? Bool ?? false)
            }
            if let s = q["surfrider"] as? [String: Any] {
                surfrider = SurfriderSample(value: Parsers.double(s["value"]), date: s["date"] as? String,
                                            over: s["over"] as? Bool ?? false, caution: s["caution"] as? Bool ?? false,
                                            stale: s["stale"] as? Bool ?? false)
            }
        }
        if let wt = o["waterTemp"] as? [String: Any] {
            waterTempF = Parsers.double((wt["latest"] as? [String: Any])?["v"])
            waterTempWhere = wt["name"] as? String
            waterTempHistory = points(wt["history"])
        }
        streamID = (o["webcam"] as? [String: Any])?["youtubeId"] as? String
        sources = (o["sources"] as? [[String: Any]])?.compactMap { s in
            guard let name = s["name"] as? String, let display = s["displayName"] as? String else { return nil }
            return ProviderSource(name: name, displayName: display, usage: s["usage"] as? String ?? "",
                                  fetchedAt: (s["fetchedAt"] as? String).flatMap(Parsers.isoTime),
                                  url: (s["url"] as? String).flatMap(URL.init(string:)))
        }
        failed = (o["failed"] as? [[String: Any]])?.compactMap { $0["feed"] as? String } ?? []
    }
}
