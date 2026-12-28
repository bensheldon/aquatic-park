import Foundation

/// Decides which Live Activities to have. Pure, so tests can give it any time.
///
/// Each session lists how many hours before the swim a Live Activity appears, from 1 to 24. For a
/// 4 pm swim with 2 and 10 hours before, one appears at 6 am and another at 2 pm, the same day; for
/// a 6:30 am swim, 10 hours before is 8:30 pm the day before. Only one shows at a time: each ends
/// when the next appears, or after 8 hours, iOS's limit, if that comes first. The last ends when the
/// swim's own appears at its start, which stays its full 8 hours, showing the latest conditions.
/// Different swims don't affect each other: one that has started and the next one's preparation both show.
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
    /// How far back to look for swims whose own Live Activity may still be on screen. It can appear
    /// late (with "Show on lock screen"), and then has 8 hours from there, but never goes past a day.
    static let lookBack: TimeInterval = 24 * 3600
    /// iOS can't schedule an end, but it can end a Live Activity now and keep it on the lock screen
    /// until a set time. So when the app runs this close to the start, it does that with the
    /// preparatory one, which then goes at the start even if the app doesn't run again. Until then its
    /// content can't change and it's gone from the Dynamic Island, so this is short. It's long enough
    /// for about two background refreshes, which iOS runs at most every 15 minutes or so.
    static let earlyEnd: TimeInterval = 30 * 60
    /// At most this many Live Activities at once, showing or waiting to show, nearest first. iOS
    /// limits how many an app can have (it doesn't say how many), so the app keeps it small and
    /// stops asking when iOS says it's at its limit.
    static let limit = 4

    struct Plan: Equatable {
        var request: [ScheduleAlert]
        /// Live Activities (by id) to end: deleted, changed, handed over or over.
        var end: [String]
        /// Those of `end` whose 8 hours at the start are over. iOS decides how long they stay on the
        /// lock screen. The others go at once.
        var over: Set<String> = []
    }

    /// How soon to ask iOS for the next background refresh: 15 minutes while a Live Activity
    /// showing current conditions ("Now", or any after the start) is on screen or appears
    /// within the hour, so its numbers stay fresh; otherwise an hour, so iOS doesn't cut the app's
    /// refreshes for ones that change nothing. Sooner if that's when a preparatory one can be ended
    /// early (see `earlyEnd`).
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
        let usual: TimeInterval = live ? 15 * 60 : 3600
        let untilEarlyEnd = swims.flatMap(alerts).filter { $0.hours > 0 && $0.endAt == $0.occurrence.start && $0.endAt > now }
            // Already that close: try again soon, in case the last run couldn't end it.
            .map { a in a.endAt - earlyEnd > now ? (a.endAt - earlyEnd).timeIntervalSince(now) : 15 * 60 }
        return min(usual, untilEarlyEnd.min() ?? usual)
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

    /// A swim's Live Activities, earliest first.
    /// Each entry ends when the next appears, at the start at the latest, or after 8 hours. The
    /// one at the start, if on, shows the current conditions for 8 hours. `appeared`: when each one
    /// really appeared, by id, if later than planned: iOS counts its 8 hours from then.
    static func alerts(_ o: ScheduleOccurrence, appeared: [String: Date]) -> [ScheduleAlert] {
        func full(_ id: String, _ at: Date) -> Date { max(at, appeared[id] ?? at) + TimeInterval(totalHours * 3600) }
        let starts = o.session.hoursBefore.sorted(by: >).map { ($0, o.start - TimeInterval($0 * 3600)) }
        let entries = starts.enumerated().map { i, entry in
            let (hours, at) = entry
            let id = "\(o.id)|h\(hours)\(o.session.nowHours.contains(hours) ? "now" : "")"
            let next = i + 1 < starts.count ? starts[i + 1].1 : o.start
            return ScheduleAlert(occurrence: o, hours: hours, startAt: at, endAt: min(full(id, at), next), nextAt: next,
                             otherDay: !Schedule.calendar.isDate(at, inSameDayAs: o.start), current: o.session.nowHours.contains(hours), id: id)
        }
        guard o.session.atStart else { return entries }
        let id = ownID(o)
        return entries + [ScheduleAlert(occurrence: o, hours: 0, startAt: o.start, endAt: full(id, o.start), nextAt: nil,
                                        otherDay: false, current: true, id: id)]
    }
    static func alerts(_ o: ScheduleOccurrence) -> [ScheduleAlert] { alerts(o, appeared: [:]) }

    /// The id of the swim's own Live Activity, at its start.
    private static func ownID(_ o: ScheduleOccurrence) -> String { "\(o.id)|start" }

    /// Every Live Activity of the swims around `now`, whether or not its time is up.
    private static func all(_ sessions: [Schedule], now: Date, log: ScheduleActivityLog) -> [ScheduleAlert] {
        ScheduleOccurrence.upcoming(sessions, from: now - lookBack, to: now + horizon).flatMap { alerts($0, appeared: log.appeared) }
    }

    /// Those to have now, on screen or waiting: the nearest few whose time isn't up.
    private static func wanted(_ all: [ScheduleAlert], now: Date) -> [ScheduleAlert] {
        Array(all.filter { $0.endAt > now }.sorted { ($0.startAt ?? now, $0.id) < ($1.startAt ?? now, $1.id) }.prefix(limit))
    }

    /// `existing`: the ids of the Live Activities showing or waiting to show, stale ones included.
    /// `ended`: those that ended but may still be on the lock screen. `log`: what the app has asked
    /// for, so one the user cleared isn't asked for again.
    static func plan(sessions: [Schedule], now: Date, existing: [String], ended: [String] = [], log: ScheduleActivityLog = ScheduleActivityLog()) -> Plan {
        let all = all(sessions, now: now, log: log), wanted = wanted(all, now: now)
        let listed = Set(existing + ended), wantedIDs = Set(wanted.map(\.id))
        let request = wanted.filter { a in
            if listed.contains(a.id) { return false }
            guard log.ids.contains(a.id) else { return true }
            // One that hasn't appeared yet can't have been cleared, so if it's gone, it's asked for again.
            return !log.endedEarly.contains(a.id) && (log.appeared[a.id] ?? a.startAt ?? now) > now
        }.map { a -> ScheduleAlert in
            guard let at = a.startAt, at <= now else { return a }
            var a = a; a.startAt = nil
            a.endAt = min(now + TimeInterval(totalHours * 3600), a.nextAt ?? .distantFuture)
            return a
        }
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // An ended one can stay on the lock screen for hours, so it goes too, once its swim is
        // deleted or changed, or the next one has appeared.
        let leftOver = ended.filter { id in byID[id].map { ($0.nextAt ?? .distantFuture) <= now } ?? true }
        let end = existing.filter { !wantedIDs.contains($0) }
        return Plan(request: request, end: end + leftOver,
                    over: Set(end.filter { id in byID[id].map { $0.hours == 0 && $0.endAt <= now } ?? false }))
    }

    /// The preparatory Live Activities to end now but keep on the lock screen until the start (see
    /// `earlyEnd`). Only once the swim's own is scheduled, if it has one: otherwise nothing would
    /// show at the start until the app is opened.
    static func toEndEarly(sessions: [Schedule], now: Date, existing: [String], log: ScheduleActivityLog) -> [ScheduleAlert] {
        wanted(all(sessions, now: now, log: log), now: now).filter { a in
            let start = a.occurrence.start
            return a.hours > 0 && a.endAt == start && start - earlyEnd <= now && (a.startAt ?? now) <= now && existing.contains(a.id)
                && (!a.occurrence.session.atStart || existing.contains(ownID(a.occurrence)))
        }
    }

    /// The Live Activities that should be on screen now, but that the user cleared. `listed`: the ids
    /// iOS lists, in any state. When it isn't certain that the user cleared one, it isn't here.
    static func cleared(sessions: [Schedule], now: Date, listed: Set<String>, log: ScheduleActivityLog) -> [ScheduleAlert] {
        wanted(all(sessions, now: now, log: log), now: now).filter { a in
            guard log.ids.contains(a.id), let appeared = log.appeared[a.id] else { return false }
            return appeared <= now && !log.endedEarly.contains(a.id) && !listed.contains(a.id)
        }
    }

    /// The swims that have started and whose own Live Activity should still be showing, first started first.
    static func running(sessions: [Schedule], now: Date, log: ScheduleActivityLog) -> [ScheduleOccurrence] {
        all(sessions, now: now, log: log).filter { $0.hours == 0 && $0.occurrence.start < now && $0.endAt > now }.map(\.occurrence)
    }

    /// Whether a Live Activity should appear, end or be ended early after `from`, up to `to`. An open
    /// app checks this every minute, so it doesn't wait for the hourly refresh.
    static func changes(sessions: [Schedule], from: Date, to: Date, log: ScheduleActivityLog) -> Bool {
        all(sessions, now: to, log: log).contains { a in
            [a.startAt, a.endAt, a.hours > 0 ? a.occurrence.start - earlyEnd : nil].contains { $0.map { from < $0 && $0 <= to } ?? false }
        }
    }
}
