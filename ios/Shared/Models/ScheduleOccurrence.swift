import Foundation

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
