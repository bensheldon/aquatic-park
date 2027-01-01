import Foundation

/// The conditions at one time, in a few values: what the widgets (and later swim sessions) show.
/// Pure, so tests can give it any data and time. Each value is nil where the data doesn't cover
/// the time.
struct Glance: Equatable {
    var time: Date
    /// The current in knots: positive floods, negative ebbs.
    var current: Double?
    /// "Building flood", "Max ebb", "Slack" and so on.
    var kind: String?
    /// The arrow's tilt and shaft length (see `CurrentTilt`).
    var tilt: Double = 0
    var length: Double = 1
    /// The next current event after `time`: a peak or a slack.
    var next: Event?
    /// The tide height in feet, and whether it's rising.
    var tide: Double?
    var tideRising: Bool?
    /// The next high or low tide after `time`.
    var nextTide: Event?
    /// Only up to 3 hours after the data ends.
    var waterTempF: Double?
    var airTempF: Double?
    var windKt: Int?
    /// Where the wind comes from, as a compass point ("WNW").
    var windFrom: String?
    /// A small craft advisory is in effect at `time`. Only Live Activities show it.
    var advisory = false
    var rainChance: Int?
    /// The US Air Quality Index, modeled.
    var aqi: Int?
    /// The water quality sample in effect at `time`, the city's or Surfrider's (see `QualityBand.shown`).
    var quality: QualityBand.Shown?
    /// What the city says about the beach at `time`.
    var beach = BeachStatus()
    /// The beach warning in effect at `time`. It shows in place of the quality.
    var warning: BeachWarning? {
        get { beach.warning }
        set { beach.warning = newValue; if newValue != nil { beach.safe = false } }
    }
    /// The sample's age in days, counted from now for a time still ahead.
    var sampleDays: Int?
    var sky: String?

    /// Below this speed (shown as 0.0 kt) the current counts as slack.
    static let slack = 0.05

    /// `now`: the real time, when `time` is another one. Ages never count past it.
    init(at time: Date, feeds f: ParsedFeeds, now: Date? = nil) {
        self.time = time
        func covered(_ pts: [Point]?) -> Double? {
            guard let pts, let first = pts.first, let last = pts.last, time >= first.t, time <= last.t else { return nil }
            return Parsers.interp(pts, at: time)
        }
        let events = f.currentEvents ?? []
        if let v = covered(f.current) {
            current = v
            kind = abs(v) < Self.slack ? "Slack" : CurrentTilt.kind(speed: v, at: time, events: events) ?? (v >= 0 ? "Flood" : "Ebb")
            if abs(v) >= Self.slack {
                tilt = CurrentTilt.degrees(at: time, events: events)
                length = CurrentTilt.length(speed: v, at: time, events: events)
            }
            // Never the event it's already at: at slack, the next event is the peak after it; at
            // "Max flood", the slack after it. So the kind and the next event never say the same thing.
            next = events.filter { $0.t > time && Self.name($0) != kind }.min { $0.t < $1.t }
        }
        if let h = covered(f.tide) {
            tide = h
            tideRising = Parsers.interp(f.tide ?? [], at: time + 600) > h
            nextTide = (f.tideHiLo ?? []).filter { $0.t > time }.min { $0.t < $1.t }
        }
        if let history = f.waterTempHistory, let first = history.first, let last = history.last,
           time >= first.t, time <= last.t + 3 * 3600 {
            waterTempF = Parsers.interp(history, at: time)
        }
        quality = QualityBand.shown(city: f.citySamples ?? (f.citySample.map { [$0] } ?? []), surfrider: f.surfrider, at: time)
        sampleDays = Parsers.daysAgo(quality?.date, now: min(time, now ?? time))
        beach = BeachStatus(status: f.cityStatus, date: f.cityStatusDate, at: time, now: now ?? time)
        airTempF = covered(f.tempF)
        aqi = covered(f.airQuality).map { Int($0.rounded()) }
        windKt = covered(f.windMph).map(Parsers.knots)
        advisory = f.advisories?.contains { $0.isInEffect(at: time) } ?? false
        rainChance = covered(f.rainPct).map { Int($0.rounded()) }
        if let hour = f.hours?.last(where: { $0.t <= time }), time.timeIntervalSince(hour.t) <= 3600 {
            windFrom = hour.wind.split(separator: " ").first.map(String.init).flatMap { Parsers.compassDegrees($0) == nil ? nil : $0 }
            sky = hour.sky.isEmpty ? nil : hour.sky
        }
    }

    /// The sample passed and the city says the beach is safe: only then does anything say "good".
    var isGood: Bool { quality?.verdict == .passed && beach.safe }

    /// 1 floods (right), -1 ebbs (left), 0 slack or unknown.
    var direction: Int {
        guard let current, abs(current) >= Self.slack else { return 0 }
        return current >= 0 ? 1 : -1
    }

    /// "1.3 kt", or nil without data.
    var speedText: String? { current.map { String(format: "%.1f kt", abs($0)) } }

    /// "Slack 3:40 pm" or "Max ebb 5:10 pm": the next current event.
    var nextText: String? {
        guard let next else { return nil }
        return "\(Self.name(next)) \(Self.clock(next.t))"
    }

    /// The lock screen's one line, longest first: "Unsafe, today · 1.3 kt flood · slack 3:40 pm". Where that
    /// doesn't fit during a beach warning, the next slack or peak gives way.
    var inlineTexts: [String] {
        let warning = beach.shortText(separator: ", ")
        guard let speedText else { return [warning ?? "Aquatic Park"] }
        let now = direction == 0 ? "Slack" : "\(speedText) \(direction > 0 ? "flood" : "ebb")"
        let full = [warning, now, nextText?.lowercased()].compactMap { $0 }
        return (warning == nil ? [full] : [full, Array(full.prefix(2))]).map { $0.joined(separator: " · ") }
    }

    /// An arrow pointing where the wind blows to ("↘" for a wind from the NW), as in the app.
    var windArrow: String? {
        guard let from = windFrom, let deg = Parsers.compassDegrees(from) else { return nil }
        let arrows = ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"]
        let d = (deg + 180).truncatingRemainder(dividingBy: 360)
        return arrows[Int((d + 22.5) / 45) % 8]
    }

    /// "31 MPN · 3d" or "<10 MPN · today": the sample's enterococcus count and how old it is.
    var qualityText: String? {
        guard let q = quality else { return nil }
        let age = Parsers.sampledAgo(q.date, now: time).map { $0 == "Sampled today" ? "today" : $0.replacingOccurrences(of: "Sampled ", with: "").replacingOccurrences(of: " ago", with: "") }
        return ["\(q.value) MPN", age].compactMap { $0 }.joined(separator: " · ")
    }

    /// "Slack" or "Max flood": an event's name, the same words as `kind`.
    static func name(_ e: Event) -> String { e.type == "slack" ? "Slack" : "Max \(e.type)" }

    /// "3:40 pm", in San Francisco.
    static func clock(_ t: Date) -> String { clockFormatter.string(from: t).lowercased() }
    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = sfTimeZone; f.dateFormat = "h:mm\u{00A0}a"; return f
    }()

    /// The times a widget's timeline shows: every 15 minutes from `now` for 12 hours, stopping
    /// where the current data ends. Always at least `now`.
    static func entryDates(from now: Date, until end: Date?, every step: TimeInterval = 15 * 60,
                           span: TimeInterval = 12 * 3600) -> [Date] {
        let last = min(now + span, end ?? now)
        var dates = [now]
        // On the quarter hour after `now`, so the widget changes when the clock does.
        let q = (now.timeIntervalSinceReferenceDate / step).rounded(.down) * step + step
        var t = Date(timeIntervalSinceReferenceDate: q)
        while t <= last { dates.append(t); t += step }
        return dates
    }
}
