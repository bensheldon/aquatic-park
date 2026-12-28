import Foundation

/// A swim the user plans: once on a date, or every week on some weekdays, at a time of day in
/// San Francisco. The app and the widget extension both use it.
struct Schedule: Codable, Identifiable, Equatable, Hashable {
    /// What a schedule without a label is called: the label's placeholder, and its Live Activity's name.
    static let defaultName = "Swim"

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
