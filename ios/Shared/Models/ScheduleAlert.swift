import Foundation

/// One Live Activity to have: one of a swim's "hours before" entries, or its own at the start.
struct ScheduleAlert: Equatable {
    var occurrence: ScheduleOccurrence
    /// How many hours before the swim it appears: 0 at the start.
    var hours: Int
    /// When it should appear, or nil for now.
    var startAt: Date?
    /// When the app ends it: when the next one appears, or 8 hours after it appears. iOS can't
    /// schedule an end, so the app ends it the next time it runs after this, or a little early (see
    /// `SchedulePlanner.earlyEnd`).
    var endAt: Date
    /// When the swim's next Live Activity takes over, or its start. Nil for the one at the start.
    var nextAt: Date?
    /// It appears on a day before the swim's, so it shows the swim's day.
    var otherDay: Bool
    /// "Now" rather than "Scheduled".
    var current = false
    /// Changes when anything about it changes, so an old one is ended and a new one requested.
    var id: String
}
