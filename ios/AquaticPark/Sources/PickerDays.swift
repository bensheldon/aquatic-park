import Foundation

/// The day picker's days, as the start of each day in San Francisco.
enum PickerDays {
    /// The charts can scroll back 2 days, and the API publishes today and the next 89.
    static func all(today: Date) -> [Date] {
        (-2..<DayFeed.publishedDays).compactMap { Schedule.calendar.date(byAdding: .day, value: $0, to: today) }
    }

    static func day(of t: Date) -> Date { Schedule.calendar.startOfDay(for: t) }

    /// The same time of day as `time` on another day. It counts days on the calendar, because the days
    /// when daylight saving time starts and ends aren't 24 hours long. A time that the clocks skip
    /// becomes the next one there is.
    static func time(on day: Date, sameTimeAs time: Date) -> Date {
        let cal = Schedule.calendar, c = cal.dateComponents([.hour, .minute, .second], from: time)
        return cal.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: c.second ?? 0, of: day) ?? day
    }

    /// The first and last day that have data at the same time of day as `time`. `dataEnd`: nil when
    /// later days load as they're needed, up to the last one that the API publishes.
    static func available(at time: Date, today: Date, dataStart: Date?, dataEnd: Date?) -> ClosedRange<Date>? {
        let cal = Schedule.calendar
        guard let dataStart, var last = cal.date(byAdding: .day, value: DayFeed.publishedDays - 1, to: today) else { return nil }
        var first = day(of: dataStart)
        if self.time(on: first, sameTimeAs: time) < dataStart { first = cal.date(byAdding: .day, value: 1, to: first) ?? first }
        if let dataEnd {
            var end = day(of: dataEnd)
            if self.time(on: end, sameTimeAs: time) > dataEnd { end = cal.date(byAdding: .day, value: -1, to: end) ?? end }
            last = min(last, end)
        }
        return first <= last ? first...last : nil
    }
}
