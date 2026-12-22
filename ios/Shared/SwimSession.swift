import Foundation

/// A swim the user plans: once on a date, or every week on some weekdays, at a time of day in
/// San Francisco. The app and the widget extension both use it.
struct SwimSession: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var label = ""
    /// The time of day (in San Francisco) of every swim. A swim that doesn't repeat also takes its
    /// date from here.
    var start: Date
    /// The weekdays it repeats on, as `Calendar` numbers it: 1 is Sunday, 7 is Saturday. Empty
    /// means it happens once, on `start`'s date.
    var weekdays: Set<Int> = []
    /// How many hours before the swim its Live Activity appears: 1 to 7 (see `SwimPlanner`).
    var leadHours = SwimPlanner.defaultLeadHours
    /// The time of day of an optional preparation Live Activity, to decide whether to swim: the
    /// last such time before the swim's own Live Activity appears. For a 6:30 am swim, 8 pm the
    /// night before; for a 5 pm swim after work, 7 am that morning. Nil means none.
    var prepTime: Date?

    init(id: UUID = UUID(), label: String = "", start: Date, weekdays: Set<Int> = [],
         leadHours: Int = SwimPlanner.defaultLeadHours, prepTime: Date? = nil) {
        self.id = id; self.label = label; self.start = start; self.weekdays = weekdays
        self.leadHours = leadHours; self.prepTime = prepTime
    }

    /// Sessions saved before these choices existed get the defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
        start = try c.decode(Date.self, forKey: .start)
        weekdays = try c.decodeIfPresent(Set<Int>.self, forKey: .weekdays) ?? []
        // Before each session had its own, build 32 had one setting for all of them.
        let saved = AppGroup.defaults.integer(forKey: "swimLeadHours")
        let lead = try c.decodeIfPresent(Int.self, forKey: .leadHours) ?? (SwimPlanner.leadChoices.contains(saved) ? saved : SwimPlanner.defaultLeadHours)
        leadHours = SwimPlanner.leadChoices.contains(lead) ? lead : SwimPlanner.defaultLeadHours
        prepTime = try c.decodeIfPresent(Date.self, forKey: .prepTime)
    }

    var repeats: Bool { !weekdays.isEmpty }

    /// Calendar math in San Francisco time, so a 4 pm swim stays at 4 pm across daylight saving.
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian); c.timeZone = sfTimeZone; c.locale = Locale(identifier: "en_US_POSIX"); return c
    }

    /// Every swim that starts from `from` up to `to`, soonest first. A swim is only a start time,
    /// so once it starts it's no longer upcoming.
    func occurrences(from: Date, to: Date) -> [SwimOccurrence] {
        let cal = Self.calendar
        guard repeats else {
            return start >= from && start < to ? [SwimOccurrence(session: self, start: start)] : []
        }
        let time = cal.dateComponents([.hour, .minute], from: start)
        var day = cal.startOfDay(for: from)
        var result: [SwimOccurrence] = []
        while day < to {
            if weekdays.contains(cal.component(.weekday, from: day)),
               let s = cal.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: day),
               s >= from, s < to {
                result.append(SwimOccurrence(session: self, start: s))
            }
            guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }

    /// What the list shows under the time, as the Clock app does: "Every day", "Weekdays",
    /// "Weekends", "Mon Tue Wed Thu", or the date of a swim that doesn't repeat ("Fri, Jan 1, 2027").
    var repeatText: String {
        switch weekdays {
        case []: return Self.dateFormatter.string(from: start)
        case Set(1...7): return "Every day"
        case Set(2...6): return "Weekdays"
        case [1, 7]: return "Weekends"
        default: return Self.weekdayOrder.filter(weekdays.contains).map { Self.shortName($0) }.joined(separator: " ")
        }
    }

    /// The label and the repeat text: "Morning swim, Weekdays".
    var summary: String { label.isEmpty ? repeatText : "\(label), \(repeatText)" }

    /// Monday first, as a swimmer's week reads.
    static let weekdayOrder = [2, 3, 4, 5, 6, 7, 1]
    static func shortName(_ weekday: Int) -> String { calendar.shortWeekdaySymbols[weekday - 1] }
    static func name(_ weekday: Int) -> String { calendar.weekdaySymbols[weekday - 1] }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = sfTimeZone; f.dateFormat = "EEE, MMM d, yyyy"; return f
    }()
}

/// One swim on one day.
struct SwimOccurrence: Equatable, Hashable, Identifiable {
    var session: SwimSession
    var start: Date
    /// Changes when anything shown about the swim changes, so a Live Activity for an old version
    /// of it gets ended and a new one started.
    var id: String { "\(session.id.uuidString)|\(Int(start.timeIntervalSince1970))|\(session.label)" }

    /// The Swims tab's list: every swim in the next `days` days, plus the next swim of each
    /// session that has none in that time (a one-time swim further out), soonest first.
    static func list(_ sessions: [SwimSession], now: Date, days: Int = 7) -> [SwimOccurrence] {
        let soon = upcoming(sessions, from: now, to: now + Double(days) * 86400)
        let have = Set(soon.map(\.session.id))
        // A repeating session always has a swim within a week, so only one-time swims are left.
        let later = sessions.filter { !have.contains($0.id) && !$0.repeats && $0.start >= now }.map { SwimOccurrence(session: $0, start: $0.start) }
        return (soon + later).sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    /// The soonest swims of every session, from `from` up to `to`.
    static func upcoming(_ sessions: [SwimSession], from: Date, to: Date) -> [SwimOccurrence] {
        sessions.flatMap { $0.occurrences(from: from, to: to) }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }
}

/// The saved swim sessions: JSON in the App Group, so the widget extension can read them too.
enum SwimSessions {
    static let key = "swimSessions"

    static func load(_ defaults: UserDefaults = AppGroup.defaults) -> [SwimSession] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([SwimSession].self, from: data)) ?? []
    }

    /// Drops one-time swims that started over a day ago: they can't happen again.
    static func pruned(_ sessions: [SwimSession], now: Date) -> [SwimSession] {
        sessions.filter { $0.repeats || $0.start >= now - 86400 }
    }

    static func save(_ sessions: [SwimSession], to defaults: UserDefaults = AppGroup.defaults) {
        if let data = try? JSONEncoder().encode(sessions) { defaults.set(data, forKey: key) }
    }
}

/// One Live Activity to have: a swim's own, or its preparation.
struct SwimAlert: Equatable {
    var occurrence: SwimOccurrence
    /// A preparation, to decide whether to swim, rather than the swim's own.
    var prep: Bool
    /// When it should appear, or nil for now.
    var startAt: Date?
    /// When the app ends it.
    var endAt: Date
    /// Changes when anything about it changes, so an old one is ended and a new one requested.
    var id: String
}

/// Decides which Live Activities to have. Pure, so tests can give it any time.
///
/// iOS ends a Live Activity 8 hours after it starts, and an app can't extend that. Each session
/// picks how many of those hours come before the swim (1 to 7, 4 by default); the rest come after
/// it starts, showing the latest conditions. A session can also have a preparation Live Activity
/// at a time of day before that, which lasts until the swim's own appears:
/// - A 6:30 am swim: a preparation at 8 pm the night before, to decide whether to swim in the
///   morning, then the swim's own at 4:30 am (2 hours before), in case the predictions changed.
/// - A 5 pm swim after work: a preparation at 7 am that morning, to decide whether to pack the
///   gear, then the swim's own at 1 pm (4 hours before).
enum SwimPlanner {
    static let totalHours = 8
    static let leadChoices = 1...7
    static let defaultLeadHours = 4
    static func afterHours(lead: Int) -> Int { totalHours - lead }

    /// "Appears 2 hours before your swim and stays 6 hours after it starts. The preparation
    /// appears at 8:00 pm the day before and stays until then. iOS shows a Live Activity for at
    /// most 8 hours."
    static func explanation(_ s: SwimSession) -> String {
        func hours(_ n: Int) -> String { n == 1 ? "1 hour" : "\(n) hours" }
        var parts = ["Appears \(hours(s.leadHours)) before your swim and stays \(hours(afterHours(lead: s.leadHours))) after it starts."]
        if let prep = s.prepTime {
            let o = SwimOccurrence(session: s, start: s.start)
            let at = prepStart(o, clock: prep)
            let dayBefore = !SwimSession.calendar.isDate(at, inSameDayAs: s.start)
            parts.append("The preparation appears at \(Glance.clock(at).replacingOccurrences(of: "\u{00A0}", with: " "))\(dayBefore ? " the day before" : "") and stays until then.")
        }
        parts.append("iOS shows a Live Activity for at most 8 hours.")
        return parts.joined(separator: " ")
    }

    /// Only swims this soon are scheduled. The app checks again on each launch, refresh and
    /// background refresh, so later swims get scheduled as they come closer.
    static let horizon: TimeInterval = 3 * 24 * 3600
    /// At most this many swims at once get Live Activities, started or waiting to start.
    static let limit = 4

    struct Plan: Equatable {
        /// Live Activities to request.
        var request: [SwimAlert]
        /// Live Activities (by id) to end: deleted, changed or over.
        var end: [String]
    }

    /// The time whose conditions a swim's Live Activity shows: the swim's start until then, and
    /// after that, now.
    static func conditionsTime(start: Date, now: Date) -> Date { max(start, now) }

    /// When a swim's own Live Activity appears.
    static func swimStart(_ o: SwimOccurrence) -> Date { o.start - TimeInterval(o.session.leadHours * 3600) }

    /// The last time `clock` (a time of day) comes before the swim's own Live Activity.
    static func prepStart(_ o: SwimOccurrence, clock: Date) -> Date {
        let cal = SwimSession.calendar, c = cal.dateComponents([.hour, .minute], from: clock)
        let main = swimStart(o)
        var day = cal.startOfDay(for: main)
        for _ in 0..<3 {
            if let t = cal.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: 0, of: day), t < main { return t }
            day = cal.date(byAdding: .day, value: -1, to: day) ?? day - 86400
        }
        return main
    }

    /// Every Live Activity the sessions call for, preparation first.
    static func alerts(_ o: SwimOccurrence) -> [SwimAlert] {
        let main = swimStart(o)
        var out: [SwimAlert] = []
        if let clock = o.session.prepTime {
            let at = prepStart(o, clock: clock)
            let c = SwimSession.calendar.dateComponents([.hour, .minute], from: clock)
            out.append(SwimAlert(occurrence: o, prep: true, startAt: at, endAt: main,
                                 id: "\(o.id)|prep|\(c.hour ?? 0):\(c.minute ?? 0)|\(o.session.leadHours)"))
        }
        out.append(SwimAlert(occurrence: o, prep: false, startAt: main, endAt: main + TimeInterval(totalHours * 3600),
                             id: "\(o.id)|swim|\(o.session.leadHours)"))
        return out
    }

    /// `existing`: the ids of the Live Activities showing or waiting to show. `requested`: every
    /// id the app has asked for and not forgotten, so one the user dismissed isn't asked for again.
    static func plan(sessions: [SwimSession], now: Date, existing: [String], requested: Set<String> = []) -> Plan {
        let swims = SwimOccurrence.upcoming(sessions, from: now - TimeInterval(totalHours * 3600), to: now + horizon)
        let wanted = swims.flatMap(alerts).filter { $0.endAt > now }
        let kept = Array(Dictionary(grouping: wanted, by: \.occurrence).keys.sorted { $0.start < $1.start }.prefix(limit))
        let keep = Set(kept)
        let chosen = wanted.filter { keep.contains($0.occurrence) }
        let have = Set(existing), chosenIDs = Set(chosen.map(\.id))
        let request = chosen.filter { !have.contains($0.id) && !requested.contains($0.id) }.map { a -> SwimAlert in
            var a = a; if let at = a.startAt, at <= now { a.startAt = nil }; return a
        }
        return Plan(request: request, end: existing.filter { !chosenIDs.contains($0) })
    }
}

/// The Live Activities the app has asked for, by id, with when each one's time is up. One that's
/// gone before then was dismissed by the user, so the app doesn't ask for it again until the user
/// taps "Show on lock screen". Saved in the App Group.
struct SwimActivityLog: Codable, Equatable {
    var ends: [String: Date] = [:]

    var ids: Set<String> { Set(ends.keys) }

    mutating func requested(_ alerts: [SwimAlert], now: Date) {
        for a in alerts { ends[a.id] = a.endAt }
    }

    /// The ids asked for, still within their time, that aren't showing or waiting to show.
    func dismissed(live: Set<String>, now: Date) -> Set<String> {
        Set(ends.filter { $0.value > now && !live.contains($0.key) }.keys)
    }

    /// Forgets a swim's Live Activities, so they're asked for again.
    mutating func forget(occurrence: String) {
        ends = ends.filter { !$0.key.hasPrefix(occurrence + "|") }
    }

    mutating func prune(now: Date) { ends = ends.filter { $0.value > now } }

    static let key = "swimActivityLog"
    static func load(_ d: UserDefaults = AppGroup.defaults) -> SwimActivityLog {
        d.data(forKey: key).flatMap { try? JSONDecoder().decode(SwimActivityLog.self, from: $0) } ?? SwimActivityLog()
    }
    func save(_ d: UserDefaults = AppGroup.defaults) {
        if let data = try? JSONEncoder().encode(self) { d.set(data, forKey: Self.key) }
    }
}
