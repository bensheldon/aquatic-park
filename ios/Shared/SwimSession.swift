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

/// Decides which swims get a Live Activity. Pure, so tests can give it any time.
enum SwimPlanner {
    /// A swim's Live Activity starts this long before it.
    /// iOS ends a Live Activity 8 hours after it starts, and an app can't extend that. The user
    /// picks how many of those hours come before the swim (1 to 7, 4 by default); the rest come
    /// after it starts, showing the latest conditions.
    static let totalHours = 8
    static let leadChoices = 1...7
    static let defaultLeadHours = 4
    static let leadKey = "swimLeadHours"

    /// The saved choice, kept within the limits.
    static func leadHours(_ defaults: UserDefaults = AppGroup.defaults) -> Int {
        let h = defaults.integer(forKey: leadKey)
        return leadChoices.contains(h) ? h : defaultLeadHours
    }
    static func afterHours(lead: Int) -> Int { totalHours - lead }

    /// "Appears 4 hours before your swim and stays 4 hours after it starts."
    static func explanation(lead: Int) -> String {
        func hours(_ n: Int) -> String { n == 1 ? "1 hour" : "\(n) hours" }
        return "Appears \(hours(lead)) before your swim and stays \(hours(afterHours(lead: lead))) after it starts. iOS shows a Live Activity for at most 8 hours."
    }
    /// Only swims this soon are scheduled. The app checks again on each launch, refresh and
    /// background refresh, so later swims get scheduled as they come closer.
    static let horizon: TimeInterval = 3 * 24 * 3600
    /// At most this many Live Activities at once, started or waiting to start.
    static let limit = 4

    struct Plan: Equatable {
        /// Swims to request a Live Activity for, with when it should start: 4 hours before the
        /// swim, or now if that's already past (nil).
        var request: [(occurrence: SwimOccurrence, startAt: Date?)]
        /// Activities (by occurrence id) to end: their swim was deleted or changed, or started longer ago than the hours it stays after.
        var end: [String]

        static func == (a: Plan, b: Plan) -> Bool {
            a.request.map(\.occurrence) == b.request.map(\.occurrence) && a.request.map(\.startAt) == b.request.map(\.startAt) && a.end == b.end
        }
    }

    /// The time whose conditions a swim's Live Activity shows: the swim's start until then, and
    /// after that, now.
    static func conditionsTime(start: Date, now: Date) -> Date { max(start, now) }

    /// `existing`: the occurrence ids of the Live Activities already requested.
    static func plan(sessions: [SwimSession], now: Date, existing: [String], leadHours: Int = defaultLeadHours) -> Plan {
        let lead = TimeInterval(leadHours * 3600), after = TimeInterval(afterHours(lead: leadHours) * 3600)
        let wanted = Array(SwimOccurrence.upcoming(sessions, from: now - after, to: now + horizon).prefix(limit))
        let wantedIDs = Set(wanted.map(\.id)), have = Set(existing)
        let request = wanted.filter { !have.contains($0.id) }.map { o -> (SwimOccurrence, Date?) in
            let at = o.start - lead
            return (o, at > now ? at : nil)
        }
        return Plan(request: request.map { (occurrence: $0.0, startAt: $0.1) }, end: existing.filter { !wantedIDs.contains($0) })
    }
}
