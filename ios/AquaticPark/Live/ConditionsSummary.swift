import SwiftUI

/// The written summary under the webcam: the conditions at a time, and what changes next.
/// Pure, so tests can give it any data and time.
struct ConditionsSummary: Equatable {
    struct Inputs {
        var current: [Point] = []
        var currentEvents: [Event] = []
        var hours: [HourForecast] = []
        var tempF: [Point] = []
        var rainPct: [Point] = []
        /// Cloud cover, in percent.
        var skyCover: [Point] = []
        var windMph: [Point] = []
        var gustMph: [Point] = []
        var advisories: [SmallCraftAdvisory] = []
        var airQuality: [Point] = []
        var waterTempHistory: [Point] = []
        var citySamples: [CitySample] = []
        var surfrider: SurfriderSample?
        /// The city's beach status ("safe", "posted" and so on) and its day.
        var cityStatus: String?
        var cityStatusDate: String?
        /// Temperatures in °F, as the phone's measurement setting asks; otherwise °C.
        var fahrenheit = Temperature.fahrenheit
        /// The time is still ahead, so the temperatures say "Forecast".
        var ahead = false
        /// The real time, when the summary is for another one. The status's age never counts past it.
        var now: Date?
    }

    /// One paragraph per topic: a beach warning, current, sky and wind, temperatures, quality. Empty topics are left out.
    var paragraphs: [String]
    /// The water quality is at Surfrider's caution level, so its number is amber.
    var caution: Bool

    /// Below this speed (shown as 0.0 kt) the current counts as slack, as in the tab bar.
    static let slack = 0.05
    /// A chance of rain at or above this counts as rain expected.
    static let rainChance = 40.0
    /// How far ahead the summary looks for the next change.
    static let lookAhead: TimeInterval = 24 * 3600
    /// The wind counts as changed when it differs by this many knots.
    static let windChange = 5.0
    static let ktPerMph = 0.868976

    init(_ d: Inputs, at time: Date) {
        paragraphs = [
            Self.warningText(d, time),
            Self.currentText(d, time),
            [Self.waterTempText(d, time), Self.airTempText(d, time)].compactMap { $0 }.joined(separator: " "),
            [Self.windText(d, time), Self.advisoryText(d, time)].compactMap { $0 }.joined(separator: " "),
            [Self.skyText(d, time), Self.cloudText(d, time)].compactMap { $0 }.joined(separator: " "),
            [Self.qualityText(d, time), Self.aqiText(d, time)].compactMap { $0 }.joined(separator: " "),
        ].compactMap { $0 }.filter { !$0.isEmpty }
        caution = Self.sample(d, time)?.verdict == .caution
    }

    // MARK: - Current

    static func currentText(_ d: Inputs, _ time: Date) -> String? {
        guard let first = d.current.first, let last = d.current.last, time >= first.t, time <= last.t else { return nil }
        let v = Parsers.interp(d.current, at: time)
        let next = d.currentEvents.filter { $0.t > time }.sorted { $0.t < $1.t }
        if abs(v) < slack {
            guard let e = next.first(where: { $0.type != "slack" }) else { return "Current is slack." }
            return "Current is slack, turning to \(e.type) with a peak of \(kt(e.v)) at \(when(e.t, from: time))."
        }
        var s = "Current is \(v >= 0 ? "flooding" : "ebbing") at \(kt(v))"
        // The next event, then the one after it: a peak then a slack, or a slack then a peak.
        guard let e = next.first else { return s + "." }
        s += e.type == "slack" ? ", dying to slack at \(when(e.t, from: time))."
                               : ", building to max \(e.type) of \(kt(e.v)) at \(when(e.t, from: time))."
        if next.count > 1 {
            let f = next[1]
            s += f.type == "slack" ? " Next slack is at \(when(f.t, from: time))."
                                   : " Next max \(f.type) is \(kt(f.v)) at \(when(f.t, from: time))."
        }
        return s
    }

    // MARK: - Sky and wind

    static func skyText(_ d: Inputs, _ time: Date) -> String? {
        guard let hour = d.hours.last(where: { $0.t <= time }), time.timeIntervalSince(hour.t) <= 3600 else { return nil }
        let base = hour.sky.lowercased(), sky = base
        let raining = isRain(base) || chance(d.rainPct, at: time).map { $0 >= rainChance } == true
        // The whole forecast, not just the next day: rain is worth knowing about days ahead.
        let future = d.rainPct.filter { $0.t > time }.sorted { $0.t < $1.t }
        if raining {
            // When the rain stops.
            if let stop = future.first(where: { $0.v < rainChance }) {
                return "Weather is \(sky), with rain until \(when(stop.t, from: time))."
            }
            return "Weather is \(sky)."
        }
        guard let start = future.firstIndex(where: { $0.v >= rainChance }) else {
            guard let last = future.last else { return "Weather is \(sky)." }
            return "Weather is \(sky), with no rain expected through \(day(last.t, from: time))."
        }
        let end = future[start...].first(where: { $0.v < rainChance })
        let from = when(future[start].t, from: time)
        if let end {
            return "Weather is \(sky), with rain expected \(from) through \(day(end.t, from: future[start].t) == "today" ? clock(end.t) : when(end.t, from: time))."
        }
        return "Weather is \(sky), with rain expected from \(from)."
    }

    private static func isRain(_ sky: String) -> Bool {
        ["rain", "shower", "drizzle", "thunder"].contains { sky.contains($0) }
    }

    /// The value at a time, only if the series covers it.
    private static func chance(_ pts: [Point], at time: Date) -> Double? {
        guard let first = pts.first, let last = pts.last, time >= first.t, time <= last.t else { return nil }
        return Parsers.interp(pts, at: time)
    }

    /// "Cloud cover is 55%."
    static func cloudText(_ d: Inputs, _ time: Date) -> String? {
        chance(d.skyCover, at: time).map { "Cloud cover is \(Int($0.rounded()))%." }
    }

    static func windText(_ d: Inputs, _ time: Date) -> String? {
        guard let mph = chance(d.windMph, at: time) else { return nil }
        let now = mph * ktPerMph
        let change = d.windMph
            .filter { $0.t > time && $0.t <= time + lookAhead }
            .sorted { $0.t < $1.t }
            .first { abs($0.v * ktPerMph - now) >= windChange }
        // "out of the NNW ↘": where it comes from (NWS's direction), and an arrow for where it blows.
        let from = d.hours.last(where: { $0.t <= time })?.wind.split(separator: " ").first.map(String.init)
        let out = from.flatMap { f in Parsers.compassDegrees(f).map { " out of the \(f)\(nbsp)\(arrow(toward: $0 + 180))" } } ?? ""
        // Right after the wind now, so it can't be read as the gusts after the change.
        let gust = WindGust.knots(d.gustMph, wind: d.windMph, at: time).map { ", gusting to \($0)\(nbsp)kt," } ?? ""
        guard let change else { return "Wind is \(knots(now))\(out)\(gust) for the next day." }
        let then = change.v * ktPerMph
        let verb = then > now ? "build" : "ease"
        return "Wind is \(knots(now))\(out)\(gust) until \(when(change.t, from: time)), when it will \(verb) to \(knots(then))."
    }

    /// "Small craft advisory until 9:00 pm.", or "Small craft advisory from tomorrow at 3:00 am until 9:00 am."
    static func advisoryText(_ d: Inputs, _ time: Date) -> String? {
        guard let a = SmallCraftAdvisory.shown(d.advisories, at: time) else { return nil }
        if a.isInEffect(at: time) { return "\(SmallCraftAdvisory.name) until \(when(a.ends, from: time))." }
        // The end's day only when it isn't the start's.
        let until = day(a.ends, from: a.starts) == "today" ? clock(a.ends) : when(a.ends, from: time)
        return "\(SmallCraftAdvisory.name) from \(when(a.starts, from: time)) until \(until)."
    }

    /// The nearest of eight arrows for a direction in degrees (0 is north, up).
    static func arrow(toward degrees: Double) -> String {
        let arrows = ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"]
        let d = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return arrows[Int((d + 22.5) / 45) % 8]
    }

    // MARK: - Temperatures

    static func waterTempText(_ d: Inputs, _ time: Date) -> String? {
        // Only up to 3 hours after the data ends.
        guard let first = d.waterTempHistory.first, let last = d.waterTempHistory.last,
              time >= first.t, time <= last.t + 3 * 3600 else { return nil }
        return "\(d.ahead ? "Forecast water" : "Water") temperature is \(temperature(Parsers.interp(d.waterTempHistory, at: time), d, digits: 1))."
    }

    static func airTempText(_ d: Inputs, _ time: Date) -> String? {
        guard let t = chance(d.tempF, at: time) else { return nil }
        return "\(d.ahead ? "Forecast air" : "Air") temperature is \(temperature(t, d, digits: 0))."
    }

    /// The saved unit after tapping the °F/°C toggle: the other unit, or nil (follow the system)
    /// when the other unit is the system's own.
    static func toggledUnit(saved: Bool?, system: Bool) -> Bool? {
        let shown = saved ?? system
        return !shown == system ? nil : !shown
    }

    /// "59.5°F", or "15.3°C" when the phone uses metric. The data is in °F.
    static func temperature(_ f: Double, _ d: Inputs, digits: Int) -> String {
        let v = d.fahrenheit ? f : (f - 32) * 5 / 9
        return String(format: "%.\(digits)f", v) + (d.fahrenheit ? "°F" : "°C")
    }

    // MARK: - Quality

    static func beach(_ d: Inputs, _ time: Date) -> BeachStatus {
        BeachStatus(status: d.cityStatus, date: d.cityStatusDate, at: time, now: d.now ?? time)
    }

    /// "Beach warning: Unsafe, sewage discharge, as of today."
    static func warningText(_ d: Inputs, _ time: Date) -> String? {
        beach(d, time).sentence.map { $0 + "." }
    }

    /// "today", "1 day ago" or "5 days ago", for a yyyy-MM-dd date.
    private static func ago(_ date: String?, _ time: Date) -> String? {
        Parsers.sampledAgo(date, now: time).map { $0.replacingOccurrences(of: "Sampled ", with: "").replacingOccurrences(of: "d ago", with: "\(nbsp)days ago") }
            .map { $0.hasPrefix("1\(nbsp)") ? "1\(nbsp)day ago" : $0 }
    }

    private static func sample(_ d: Inputs, _ time: Date) -> QualityBand.Shown? {
        QualityBand.shown(city: d.citySamples, surfrider: d.surfrider, at: time)
    }

    static func qualityText(_ d: Inputs, _ time: Date) -> String? {
        guard let s = sample(d, time) else { return nil }
        let tested = ago(s.date, time).map { "tested \($0)" } ?? "tested"
        // A sample that passed is only called good while the city says the beach is safe.
        let quality = s.verdict == .poor ? "poor at " : s.verdict == .passed && beach(d, time).safe ? "good at " : ""
        // "<10" is below what the test can measure: "under 10".
        let value = s.value.hasPrefix("<") ? "under " + s.value.dropFirst().trimmingCharacters(in: .whitespaces) : s.value
        return "Water quality is \(quality)\(value)\(nbsp)MPN, \(tested) by \(s.source)."
    }

    static func aqiText(_ d: Inputs, _ time: Date) -> String? {
        guard let aqi = chance(d.airQuality, at: time) else { return nil }
        let name = AirQualityCategory(aqi: aqi).name.lowercased()
        // The summary never says "good" during a beach warning, so it can't be misread as the water.
        let category = name == "good" && beach(d, time).warning != nil ? "" : "\(name) at "
        return "Air quality is \(category)AQI\(nbsp)\(Int(aqi.rounded()))."
    }

    // MARK: - Formatting

    /// A non-breaking space, between a number and its unit so they stay on one line.
    static let nbsp = "\u{00A0}"
    static func kt(_ v: Double) -> String { String(format: "%.1f", abs(v)) + nbsp + "kt" }
    static func knots(_ v: Double) -> String { "\(Int(v.rounded()))\(nbsp)kt" }

    /// "12:35 pm", in San Francisco.
    static func clock(_ t: Date) -> String {
        clockFormatter.string(from: t).replacingOccurrences(of: " AM", with: nbsp + "am").replacingOccurrences(of: " PM", with: nbsp + "pm")
    }

    /// "12:35 pm" on the same day as `from`, "tomorrow at 2:00 am" on the next, "Sunday at 2:00 am" after that.
    static func when(_ t: Date, from: Date) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = sfTimeZone
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: from), to: cal.startOfDay(for: t)).day ?? 0
        switch days {
        case ...0: return clock(t)
        case 1: return "tomorrow at \(clock(t))"
        default: return "\(weekdayFormatter.string(from: t)) at \(clock(t))"
        }
    }

    /// "today", "tomorrow" or "Monday".
    static func day(_ t: Date, from: Date) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = sfTimeZone
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: from), to: cal.startOfDay(for: t)).day ?? 0
        switch days {
        case ...0: return "today"
        case 1: return "tomorrow"
        default: return weekdayFormatter.string(from: t)
        }
    }

    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = sfTimeZone; f.dateFormat = "h:mm a"; return f
    }()
    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = sfTimeZone; f.dateFormat = "EEEE"; return f
    }()
}

extension ConditionsSummary.Inputs {
    @MainActor init(_ s: DashboardStore) {
        self.init(current: s.current, currentEvents: s.currentEvents, hours: s.hours, tempF: s.tempF, rainPct: s.rainPct, skyCover: s.skyCover,
                  windMph: s.windMph, gustMph: s.gustMph, advisories: s.advisories, airQuality: s.airQuality, waterTempHistory: s.waterTempHistory,
                  citySamples: s.citySamples.isEmpty ? (s.citySample.map { [$0] } ?? []) : s.citySamples,
                  surfrider: s.surfrider,
                  cityStatus: s.cityStatus, cityStatusDate: s.cityStatusDate)
    }
}
