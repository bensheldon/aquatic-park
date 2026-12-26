import Foundation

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
