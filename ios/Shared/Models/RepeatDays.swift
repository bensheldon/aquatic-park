import Foundation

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
