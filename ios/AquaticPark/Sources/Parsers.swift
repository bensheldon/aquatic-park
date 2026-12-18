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
    /// e.g. "WNW 15"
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

/// Pure parsers for every feed in docs/data-feeds.md. No networking here, so they're unit-testable.
enum Parsers {
    static let enteroLimit = 104.0
    static let beachStation = "BAY#211_SL"

    // MARK: - Time

    private static let noaaFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = sfTimeZone
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    static func noaaTime(_ s: String) -> Date? { noaaFormatter.date(from: s) }

    /// NOAA times requested with time_zone=gmt.
    static func gmtTime(_ s: String) -> Date? { gmtFormatter.date(from: s) }

    private static let gmtFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    static func isoTime(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }

    /// NOAA begin_date for `hoursBack` before `now`, on the hour ("yyyyMMdd HH:00", SF time).
    static func noaaBeginDate(hoursBack: Int, now: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = sfTimeZone
        f.dateFormat = "yyyyMMdd HH:00"
        return f.string(from: now.addingTimeInterval(-Double(hoursBack) * 3600))
    }

    // MARK: - JSON helpers

    private static func object(_ data: Data) throws -> [String: Any] {
        guard let o = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ParseError.shape("not an object") }
        return o
    }

    private static func array(_ o: [String: Any], path: String) throws -> [[String: Any]] {
        var cur: Any = o
        for part in path.split(separator: ".") {
            guard let d = cur as? [String: Any], let next = d[String(part)] else { throw ParseError.shape("missing \(path)") }
            cur = next
        }
        guard let a = cur as? [[String: Any]] else { throw ParseError.shape("\(path) not an array") }
        return a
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

    static func noaaPoints(_ data: Data, path: String, timeKey: String, valueKey: String) throws -> [Point] {
        try array(object(data), path: path).compactMap { p in
            guard let ts = p[timeKey] as? String, let t = noaaTime(ts), let v = double(p[valueKey]) else { return nil }
            return Point(t: t, v: v)
        }
    }

    static func noaaEvents(_ data: Data, path: String, timeKey: String, typeKey: String, valueKey: String) throws -> [Event] {
        try array(object(data), path: path).compactMap { p in
            guard let ts = p[timeKey] as? String, let t = noaaTime(ts),
                  let type = p[typeKey] as? String, let v = double(p[valueKey]) else { return nil }
            return Event(t: t, type: type, v: v)
        }
    }

    static func tideHiLo(_ data: Data) throws -> [Event] {
        try noaaEvents(data, path: "predictions", timeKey: "t", typeKey: "type", valueKey: "v")
    }

    static func currentCurve(_ data: Data) throws -> [Point] {
        try noaaPoints(data, path: "current_predictions.cp", timeKey: "Time", valueKey: "Velocity_Major")
    }

    static func currentEvents(_ data: Data) throws -> [Event] {
        try noaaEvents(data, path: "current_predictions.cp", timeKey: "Time", typeKey: "Type", valueKey: "Velocity_Major")
    }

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

    /// Latest water temperature (°F) if it's from the last 3 hours.
    static func waterTemp(_ data: Data, now: Date = Date()) throws -> Double? {
        guard let last = try array(object(data), path: "data").last,
              let ts = last["t"] as? String, let t = noaaTime(ts),
              let v = double(last["v"]) else { return nil }
        return now.timeIntervalSince(t) < 3 * 3600 ? v : nil
    }

    // MARK: - NWS

    static func hourly(_ data: Data, limit: Int = 48) throws -> [HourForecast] {
        let periods = try array(try object(data), path: "properties.periods")
        return periods.prefix(limit).compactMap { p in
            guard let st = p["startTime"] as? String, let t = isoTime(st),
                  let temp = double(p["temperature"]) else { return nil }
            let speed = (p["windSpeed"] as? String ?? "").replacingOccurrences(of: " mph", with: "")
            let dir = p["windDirection"] as? String ?? ""
            return HourForecast(t: t, temp: Int(temp.rounded()), wind: "\(dir) \(speed)".trimmingCharacters(in: .whitespaces),
                                sky: p["shortForecast"] as? String ?? "")
        }
    }

    /// Expands gridpoint values ("2026-11-15T16:00:00+00:00/PT2H") into hourly points. °C → °F if `celsius`.
    static func gridSeries(_ values: [[String: Any]], celsius: Bool) -> [Point] {
        var out: [Point] = []
        for o in values {
            guard let v0 = double(o["value"]), let vt = o["validTime"] as? String else { continue }
            let parts = vt.split(separator: "/").map(String.init)
            guard let start = isoTime(parts[0]) else { continue }
            let hours = durationHours(parts.count > 1 ? parts[1] : "PT1H")
            let v = celsius ? v0 * 9 / 5 + 32 : v0
            for k in 0..<hours { out.append(Point(t: start + Double(k) * 3600, v: v)) }
        }
        return out
    }

    /// Returns (temperature °F, chance of rain %) from the raw gridpoint response.
    /// Cloud cover (%) from the raw gridpoint response; empty if missing.
    static func skyCover(_ data: Data) -> [Point] {
        guard let o = try? object(data), let v = try? array(o, path: "properties.skyCover.values") else { return [] }
        return gridSeries(v, celsius: false)
    }

    /// Water temperature readings (°F) over a range, oldest first. Blank readings are skipped.
    static func waterTempSeries(_ data: Data) throws -> [Point] {
        try noaaPoints(data, path: "data", timeKey: "t", valueKey: "v")
    }

    static func grid(_ data: Data) throws -> (temps: [Point], rain: [Point], windMph: [Point]) {
        let o = try object(data)
        let temps = try array(o, path: "properties.temperature.values")
        let rain = try array(o, path: "properties.probabilityOfPrecipitation.values")
        // Wind is optional; NWS sends km/h.
        let wind = (try? array(o, path: "properties.windSpeed.values")) ?? []
        let mph = gridSeries(wind, celsius: false).map { Point(t: $0.t, v: $0.v * 0.621371) }
        return (gridSeries(temps, celsius: true), gridSeries(rain, celsius: false), mph)
    }

    /// ISO-8601 duration like P1DT6H or PT3H, in whole hours (min 1).
    static func durationHours(_ d: String) -> Int {
        guard let re = try? NSRegularExpression(pattern: #"P(?:(\d+)D)?(?:T(?:(\d+)H)?)?"#),
              let m = re.firstMatch(in: d, range: NSRange(d.startIndex..., in: d)) else { return 1 }
        func group(_ i: Int) -> Int {
            guard let r = Range(m.range(at: i), in: d) else { return 0 }
            return Int(d[r]) ?? 0
        }
        return max(1, group(1) * 24 + group(2))
    }

    /// Observed temperatures (°F), oldest first.
    static func observations(_ data: Data) throws -> [Point] {
        let features = try array(try object(data), path: "features")
        return features.reversed().compactMap { f in
            guard let p = f["properties"] as? [String: Any],
                  let ts = p["timestamp"] as? String, let t = isoTime(ts),
                  let temp = p["temperature"] as? [String: Any], let c = double(temp["value"]) else { return nil }
            return Point(t: t, v: c * 9 / 5 + 32)
        }
    }

    /// Observations before the first forecast hour, followed by the forecast.
    static func mergeTemps(observed: [Point], forecast: [Point]) -> [Point] {
        let first = forecast.first?.t ?? .distantFuture
        return observed.filter { $0.t < first } + forecast
    }

    // MARK: - Water quality

    static func dataSF(_ data: Data) throws -> CitySample? {
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { throw ParseError.shape("not an array") }
        guard let r = rows.first, let value = r["data"] as? String else { return nil }
        let date = String((r["sample_date"] as? String ?? "").prefix(10))
        let numeric = Double(value.filter { $0.isNumber || $0 == "." })
        let over = !value.hasPrefix("<") && (numeric ?? 0) > enteroLimit
        return CitySample(value: value, date: date, over: over)
    }

    /// SFPUC map status for the latest date: "safe" | "posted" | "discharge".
    static func replayStatus(_ data: Data) throws -> String? {
        guard let stations = try object(data)["stations"] as? [String: Any],
              let days = stations[beachStation] as? [String: Any] else { throw ParseError.shape("no station") }
        guard let latest = days.keys.sorted().last else { return nil }
        return days[latest] as? String
    }

    static func surfrider(_ data: Data) throws -> SurfriderSample? {
        let sites = try array(try object(data), path: "sites")
        guard let o = sites.first(where: { $0["key"] as? String == beachStation }) else { return nil }
        return SurfriderSample(value: double(o["value"]), date: o["date"] as? String,
                               over: o["over"] as? Bool ?? false, caution: o["caution"] as? Bool ?? false,
                               stale: o["stale"] as? Bool ?? false)
    }

    // MARK: - Webcam

    static let fallbackStreamID = "pIcWHvl_1SE"

    static func streamID(fromHTML html: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: #"youtube\.com/embed/([A-Za-z0-9_-]{11})"#),
              let m = re.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let r = Range(m.range(at: 1), in: html) else { return nil }
        return String(html[r])
    }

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
        guard let ymd else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = sfTimeZone
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: String(ymd.prefix(10))), let today = f.date(from: f.string(from: now)) else { return nil }
        let days = Int((today.timeIntervalSince(d) / 86400).rounded())
        return days <= 0 ? "Sampled today" : "Sampled \(days)d ago"
    }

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
                let dir = p["windDir"] as? String ?? "", mph = Parsers.double(p["windMph"]).map { String(Int($0)) } ?? ""
                return HourForecast(t: t, temp: Int(temp.rounded()), wind: "\(dir) \(mph)".trimmingCharacters(in: .whitespaces),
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
            cityStatus = (q["cityStatus"] as? [String: Any])?["status"] as? String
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
        sourceFetchedAt = (o["fetchedAt"] as? String).flatMap(Parsers.isoTime)
        failed = (o["failed"] as? [[String: Any]])?.compactMap { $0["feed"] as? String } ?? []
    }
}
