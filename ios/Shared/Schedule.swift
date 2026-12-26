import Foundation

/// A swim the user plans: once on a date, or every week on some weekdays, at a time of day in
/// San Francisco. The app and the widget extension both use it.
struct Schedule: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var label = ""
    /// The time of day (in San Francisco) of every swim. A swim that doesn't repeat also takes its
    /// date from here.
    var start: Date
    /// The weekdays it repeats on, as `Calendar` numbers it: 1 is Sunday, 7 is Saturday. Empty
    /// means it happens once, on `start`'s date.
    var weekdays: Set<Int> = []
    /// How many hours before the swim each of its Live Activities appears, from 1 to 24, sorted
    /// and without duplicates. For a 4 pm swim, [2, 10] means 2 pm and 6 am.
    var hoursBefore: [Int] = [SchedulePlanner.defaultHours] {
        didSet { hoursBefore = SchedulePlanner.normalized(hoursBefore); nowHours.formIntersection(hoursBefore) }
    }

    /// The entries (by hours before) whose Live Activity shows the conditions now ("Now").
    /// The others show those forecast for the start ("Scheduled", the default).
    var nowHours: Set<Int> = []
    /// A Live Activity at the start itself, with the current conditions ("At start"). On by
    /// default, and for schedules saved earlier, whose Live Activity already carried on past the start.
    var atStart = true

    init(id: UUID = UUID(), label: String = "", start: Date, weekdays: Set<Int> = [],
         hoursBefore: [Int] = [SchedulePlanner.defaultHours], nowHours: Set<Int> = [], atStart: Bool = true) {
        self.id = id; self.label = label; self.start = start; self.weekdays = weekdays
        self.hoursBefore = SchedulePlanner.normalized(hoursBefore)
        self.nowHours = nowHours.intersection(self.hoursBefore)
        self.atStart = atStart
    }

    private enum CodingKeys: String, CodingKey { case id, label, start, weekdays, hoursBefore, nowHours, atStart, leadHours, prepTime }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(label, forKey: .label); try c.encode(start, forKey: .start)
        try c.encode(weekdays, forKey: .weekdays); try c.encode(hoursBefore, forKey: .hoursBefore)
        try c.encode(nowHours.sorted(), forKey: .nowHours)
        try c.encode(atStart, forKey: .atStart)
    }

    /// Sessions saved by builds 32 and 33 had one "Appears" choice (or none: 4 hours, or build
    /// 32's setting for all swims) and an optional preparation at a time of day. Each becomes an
    /// entry: the preparation as the nearest whole number of hours before the swim.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
        start = try c.decode(Date.self, forKey: .start)
        weekdays = try c.decodeIfPresent(Set<Int>.self, forKey: .weekdays) ?? []
        atStart = try c.decodeIfPresent(Bool.self, forKey: .atStart) ?? true
        if let hours = try c.decodeIfPresent([Int].self, forKey: .hoursBefore) {
            hoursBefore = SchedulePlanner.normalized(hours)
            nowHours = Set(try c.decodeIfPresent([Int].self, forKey: .nowHours) ?? []).intersection(hoursBefore)
            return
        }
        let saved = AppGroup.defaults.integer(forKey: "swimLeadHours")
        var lead = try c.decodeIfPresent(Int.self, forKey: .leadHours) ?? ((1...7).contains(saved) ? saved : 4)
        if !(1...7).contains(lead) { lead = 4 }
        var hours = [lead]
        if let prep = try c.decodeIfPresent(Date.self, forKey: .prepTime) {
            // The last time `prep` came before the swim's own Live Activity.
            let cal = Self.calendar, hm = cal.dateComponents([.hour, .minute], from: prep)
            let main = start - TimeInterval(lead * 3600)
            var day = cal.startOfDay(for: main)
            for _ in 0..<3 {
                if let t = cal.date(bySettingHour: hm.hour ?? 0, minute: hm.minute ?? 0, second: 0, of: day), t < main {
                    hours.append(Int((start.timeIntervalSince(t) / 3600).rounded())); break
                }
                day = cal.date(byAdding: .day, value: -1, to: day) ?? day - 86400
            }
        }
        hoursBefore = SchedulePlanner.normalized(hours)
    }

    var repeats: Bool { !weekdays.isEmpty }

    /// Calendar math in San Francisco time, so a 4 pm swim stays at 4 pm across daylight saving.
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian); c.timeZone = sfTimeZone; c.locale = Locale(identifier: "en_US_POSIX"); return c
    }

    /// Every swim that starts from `from` up to `to`, soonest first. A swim is only a start time,
    /// so once it starts it's no longer upcoming.
    func occurrences(from: Date, to: Date) -> [ScheduleOccurrence] {
        let cal = Self.calendar
        guard repeats else {
            return start >= from && start < to ? [ScheduleOccurrence(session: self, start: start)] : []
        }
        let time = cal.dateComponents([.hour, .minute], from: start)
        var day = cal.startOfDay(for: from)
        var result: [ScheduleOccurrence] = []
        while day < to {
            if weekdays.contains(cal.component(.weekday, from: day)),
               let s = cal.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: day),
               s >= from, s < to {
                result.append(ScheduleOccurrence(session: self, start: s))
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
    /// The same, with the days kept together when it wraps.
    var wrappingSummary: String {
        let days = repeatText.replacingOccurrences(of: " ", with: "\u{00A0}")
        return label.isEmpty ? days : "\(label), \(days)"
    }

    /// Monday first, as a swimmer's week reads.
    static let weekdayOrder = [2, 3, 4, 5, 6, 7, 1]
    static func shortName(_ weekday: Int) -> String { calendar.shortWeekdaySymbols[weekday - 1] }
    static func name(_ weekday: Int) -> String { calendar.weekdaySymbols[weekday - 1] }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = sfTimeZone; f.dateFormat = "EEE, MMM d, yyyy"; return f
    }()
}

/// The editor's Repeats switch and weekday circles. It remembers the days the user chose, so
/// turning Repeats off and on again brings them back.
struct RepeatDays {
    /// The days saved with the schedule or tapped by the user. Empty until there are any: the day
    /// the switch preselects isn't one the user chose, so it follows the date.
    private var chosen: Set<Int>

    init(_ schedule: Schedule) { chosen = schedule.weekdays }

    /// On: the days chosen before, or the weekday of the schedule's date. Off: the date becomes
    /// that of the next upcoming swim.
    mutating func setRepeats(_ on: Bool, for schedule: inout Schedule, now: Date) {
        guard on != schedule.repeats else { return }
        if on {
            schedule.weekdays = chosen.isEmpty ? [Schedule.calendar.component(.weekday, from: schedule.start)] : chosen
        } else {
            // Nine days always include a whole week after now.
            if let next = schedule.occurrences(from: now, to: now + 9 * 86400).first { schedule.start = next.start }
            schedule.weekdays = []
        }
    }

    /// Selects or clears a day. The last selected day stays: repeating on no days means nothing.
    mutating func toggle(_ weekday: Int, for schedule: inout Schedule) {
        if schedule.weekdays == [weekday] { return }
        schedule.weekdays.formSymmetricDifference([weekday])
        chosen = schedule.weekdays
    }
}

/// One swim on one day.
struct ScheduleOccurrence: Equatable, Hashable, Identifiable {
    var session: Schedule
    var start: Date
    /// Changes when anything shown about the swim changes, so a Live Activity for an old version
    /// of it gets ended and a new one started.
    var id: String { "\(session.id.uuidString)|\(Int(start.timeIntervalSince1970))|\(session.label)" }

    /// The Swims tab's list: every swim in the next `days` days, plus the next swim of each
    /// session that has none in that time (a one-time swim further out), soonest first.
    static func list(_ sessions: [Schedule], now: Date, days: Int = 7) -> [ScheduleOccurrence] {
        let soon = upcoming(sessions, from: now, to: now + Double(days) * 86400)
        let have = Set(soon.map(\.session.id))
        // A repeating session always has a swim within a week, so only one-time swims are left.
        let later = sessions.filter { !have.contains($0.id) && !$0.repeats && $0.start >= now }.map { ScheduleOccurrence(session: $0, start: $0.start) }
        return (soon + later).sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    /// The soonest swims of every session, from `from` up to `to`.
    static func upcoming(_ sessions: [Schedule], from: Date, to: Date) -> [ScheduleOccurrence] {
        sessions.flatMap { $0.occurrences(from: from, to: to) }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }
}

/// The saved swim sessions: JSON in the App Group, so the widget extension can read them too.
/// Uninstalling the app deletes them, because iOS removes the App Group with the last app in it.
enum Schedules {
    // The saved key stays "swimSessions" so schedules saved by earlier builds load.
    static let key = "swimSessions"

    /// A copy of saved data that had a schedule the app couldn't read, kept rather than lost.
    static let unreadableKey = "swimSessions.unreadable"

    /// Each schedule is read on its own, so one that can't be read doesn't lose the others.
    static func load(_ defaults: UserDefaults = AppGroup.defaults) -> [Schedule] {
        guard let data = defaults.data(forKey: key) else { return [] }
        if let all = try? JSONDecoder().decode([Schedule].self, from: data) { return all }
        let items = (try? JSONSerialization.jsonObject(with: data)) as? [Any] ?? []
        return items.compactMap { item in
            (try? JSONSerialization.data(withJSONObject: item)).flatMap { try? JSONDecoder().decode(Schedule.self, from: $0) }
        }
    }

    /// Drops one-time swims that started over a day ago: they can't happen again.
    static func pruned(_ sessions: [Schedule], now: Date) -> [Schedule] {
        sessions.filter { $0.repeats || $0.start >= now - 86400 }
    }

    /// Before saving over data that has a schedule the app couldn't read, keeps a copy of it, so a
    /// reading failure never loses what was saved.
    static func save(_ sessions: [Schedule], to defaults: UserDefaults = AppGroup.defaults) {
        if let old = defaults.data(forKey: key), (try? JSONDecoder().decode([Schedule].self, from: old)) == nil,
           defaults.data(forKey: unreadableKey) == nil {
            defaults.set(old, forKey: unreadableKey)
        }
        if let data = try? JSONEncoder().encode(sessions) { defaults.set(data, forKey: key) }
    }
}

/// One Live Activity to have: one of a swim's "hours before" entries.
struct ScheduleAlert: Equatable {
    var occurrence: ScheduleOccurrence
    /// How many hours before the swim it appears.
    var hours: Int
    /// When it should appear, or nil for now.
    var startAt: Date?
    /// When the app ends it: when the next entry appears, or 8 hours after it appears. iOS can't
    /// schedule an end, so the app ends it the next time it runs after this.
    var endAt: Date
    /// It appears on a day before the swim's, so it shows the swim's day.
    var otherDay: Bool
    /// "Now" rather than "Scheduled".
    var current = false
    /// Changes when anything about it changes, so an old one is ended and a new one requested.
    var id: String
}

/// Decides which Live Activities to have. Pure, so tests can give it any time.
///
/// Each session lists how many hours before the swim a Live Activity appears, from 1 to 24. For a
/// 4 pm swim with 2 and 10 hours before, one appears at 6 am and another at 2 pm, the same day; for
/// a 6:30 am swim, 10 hours before is 8:30 pm the day before. Only one shows at a time: each ends
/// when the next appears, or after 8 hours, iOS's limit, if that comes first. The last stays its
/// full 8 hours, past the swim's start, showing the latest conditions.
enum SchedulePlanner {
    /// iOS ends a Live Activity 8 hours after it starts, and an app can't extend that.
    static let totalHours = 8
    static let hourChoices = 1...24
    static let defaultHours = 2

    /// Sorted, without duplicates, from 1 to 24.
    static func normalized(_ hours: [Int]) -> [Int] { Array(Set(hours.filter(hourChoices.contains))).sorted() }

    /// "6:00 AM", or "8:30 PM the day before": when an entry appears for a swim at `start`.
    static func appearsText(start: Date, hours: Int) -> String {
        let at = start - TimeInterval(hours * 3600)
        let day = Schedule.calendar.isDate(at, inSameDayAs: start) ? "" : " the day before"
        return clockFormatter.string(from: at) + day
    }
    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = sfTimeZone; f.dateFormat = "h:mm a"; return f
    }()

    /// The editor's footer.
    static func explanation(_ s: Schedule) -> String {
        var parts: [String] = []
        let h = s.hoursBefore.sorted(by: >)
        if !h.isEmpty {
            parts.append("Each appears that many hours before the start.")
            if h.count > 1 {
                parts.append("One shows at a time: each ends when the next appears.")
                if zip(h, h.dropFirst()).contains(where: { $0 - $1 > totalHours }) {
                    parts.append("iOS ends a Live Activity after 8 hours, so there can be a gap.")
                }
            }
            parts.append(s.atStart ? "The last ends when the one at the start appears." : "The last ends at the start.")
        }
        if s.atStart { parts.append("At start shows the current conditions for 8 hours.") }
        if parts.isEmpty { parts.append("No Live Activity.") }
        if !s.nowHours.isEmpty {
            parts.append("Now shows the conditions as of when the app last updated it, with their time.")
        }
        return parts.joined(separator: " ")
    }

    /// Only swims this soon are scheduled. The app checks again on each launch, refresh and
    /// background refresh, so later swims get scheduled as they come closer.
    static let horizon: TimeInterval = 3 * 24 * 3600
    /// At most this many Live Activities at once, showing or waiting to show, nearest first. iOS
    /// limits how many an app can have (it doesn't say how many), so the app keeps it small and
    /// stops asking when iOS says it's at its limit.
    static let limit = 4

    struct Plan: Equatable {
        var request: [ScheduleAlert]
        /// Live Activities (by id) to end: deleted, changed, handed over or over.
        var end: [String]
    }

    /// How soon to ask iOS for the next background refresh: 15 minutes while a Live Activity
    /// showing current conditions ("Now", or any after the start) is on screen or appears
    /// within the hour, so its numbers stay fresh; otherwise an hour, so iOS doesn't cut the app's
    /// refreshes for ones that change nothing.
    static func refreshInterval(sessions: [Schedule], now: Date) -> TimeInterval {
        let swims = ScheduleOccurrence.upcoming(sessions, from: now - TimeInterval(totalHours * 3600), to: now + 26 * 3600)
        let live = swims.flatMap(alerts).contains { a in
            let at = a.startAt ?? now
            let showing = at <= now && now < a.endAt
            let soon = at > now && at <= now + 3600
            // Showing current conditions now, or from within the hour.
            let currentNow = a.current || now >= a.occurrence.start
            let currentSoon = a.current || a.occurrence.start <= now + 3600
            return (showing && (currentNow || (currentSoon && a.endAt > a.occurrence.start))) || (soon && a.current)
        }
        return live ? 15 * 60 : 3600
    }

    /// The time whose conditions a swim's Live Activity shows. "Scheduled": the start. "Now":
    /// the time it's updated, or, scheduled ahead, the time it appears, since its content can only
    /// change when the app runs. After the swim starts, both show the latest.
    static func conditionsTime(start: Date, appears: Date, now: Date, current: Bool) -> Date {
        if now >= start { return now }
        return current ? max(now, appears) : start
    }

    /// The Live Activity's top line. The time on the right is always the time of the numbers
    /// shown: the start, for "Scheduled" before the start; otherwise the time the numbers are
    /// for, with "Now", or "As of" once iOS marks them stale, since they only change when the app
    /// runs. Then the start moves under the name: "Starts 11:00 pm", or "Started" after.
    struct Header: Equatable {
        var caption: String?
        var time: String
        var subtitle: String?
        /// The numbers are for a start that's still ahead. iOS marks a "Scheduled" one stale at
        /// its start.
        var ahead = false
    }

    /// `startText`: "11:00 pm", or "Tue 6:30 am" when it appears the day before.
    static func header(start: Date, startText: String, time: Date, current: Bool, stale: Bool) -> Header {
        if !current && time <= start { return Header(caption: "Scheduled", time: startText, subtitle: nil, ahead: !stale) }
        return Header(caption: stale ? "As of" : "Now", time: Glance.clock(time),
                      subtitle: (time < start ? "Starts " : "Started ") + startText)
    }

    /// A swim's Live Activities, earliest first, each ending when the next appears.
    /// Each entry ends when the next appears, at the start at the latest, or after 8 hours. The
    /// one at the start, if on, shows the current conditions for 8 hours.
    static func alerts(_ o: ScheduleOccurrence) -> [ScheduleAlert] {
        let starts = o.session.hoursBefore.sorted(by: >).map { ($0, o.start - TimeInterval($0 * 3600)) }
        let entries = starts.enumerated().map { i, entry in
            let (hours, at) = entry
            let full = at + TimeInterval(totalHours * 3600)
            let end = min(full, i + 1 < starts.count ? starts[i + 1].1 : o.start)
            return ScheduleAlert(occurrence: o, hours: hours, startAt: at, endAt: end,
                             otherDay: !Schedule.calendar.isDate(at, inSameDayAs: o.start), current: o.session.nowHours.contains(hours),
                             id: "\(o.id)|h\(hours)\(o.session.nowHours.contains(hours) ? "now" : "")")
        }
        guard o.session.atStart else { return entries }
        return entries + [ScheduleAlert(occurrence: o, hours: 0, startAt: o.start, endAt: o.start + TimeInterval(totalHours * 3600),
                                        otherDay: false, current: true, id: "\(o.id)|start")]
    }

    /// `existing`: the ids of the Live Activities showing or waiting to show. `requested`: every
    /// id the app has asked for and not forgotten, so one the user dismissed isn't asked for again.
    static func plan(sessions: [Schedule], now: Date, existing: [String], requested: Set<String> = []) -> Plan {
        let swims = ScheduleOccurrence.upcoming(sessions, from: now - TimeInterval(totalHours * 3600), to: now + horizon)
        let chosen = Array(swims.flatMap(alerts).filter { $0.endAt > now }
            .sorted { ($0.startAt ?? now, $0.id) < ($1.startAt ?? now, $1.id) }.prefix(limit))
        let have = Set(existing), chosenIDs = Set(chosen.map(\.id))
        let request = chosen.filter { !have.contains($0.id) && !requested.contains($0.id) }.map { a -> ScheduleAlert in
            var a = a; if let at = a.startAt, at <= now { a.startAt = nil }; return a
        }
        return Plan(request: request, end: existing.filter { !chosenIDs.contains($0) })
    }
}

/// The Live Activities the app has asked for, by id, with when each one's time is up. One that's
/// gone before then was dismissed by the user, so the app doesn't ask for it again until the user
/// taps "Show on lock screen". Saved in the App Group.
struct ScheduleActivityLog: Codable, Equatable {
    var ends: [String: Date] = [:]

    var ids: Set<String> { Set(ends.keys) }

    mutating func requested(_ alerts: [ScheduleAlert], now: Date) {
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

    /// The swim (`ScheduleOccurrence.id`) an id belongs to.
    static func occurrence(of id: String) -> String {
        id.range(of: "|", options: .backwards).map { String(id[..<$0.lowerBound]) } ?? id
    }

    mutating func prune(now: Date) { ends = ends.filter { $0.value > now } }

    // Kept from earlier builds, so their record of Live Activities carries over.
    static let key = "swimActivityLog"
    static func load(_ d: UserDefaults = AppGroup.defaults) -> ScheduleActivityLog {
        d.data(forKey: key).flatMap { try? JSONDecoder().decode(ScheduleActivityLog.self, from: $0) } ?? ScheduleActivityLog()
    }
    func save(_ d: UserDefaults = AppGroup.defaults) {
        if let data = try? JSONEncoder().encode(self) { d.set(data, forKey: Self.key) }
    }
}
