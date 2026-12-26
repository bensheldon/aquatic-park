import Foundation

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
