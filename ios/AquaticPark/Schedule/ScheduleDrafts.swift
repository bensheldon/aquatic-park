import Foundation

/// A schedule in the editor, which keeps its changes to itself until the user saves them.
struct ScheduleDraft: Identifiable {
    var schedule: Schedule
    private var repeatDays: RepeatDays
    private let original: Schedule

    init(_ schedule: Schedule) {
        self.schedule = schedule
        original = schedule
        repeatDays = RepeatDays(schedule)
    }

    /// Stays the same when the schedule changes on another device.
    var id: Schedule.ID { original.id }
    var isEdited: Bool { schedule != original }

    mutating func setRepeats(_ on: Bool, now: Date) { repeatDays.setRepeats(on, for: &schedule, now: now) }
    mutating func toggle(_ weekday: Int) { repeatDays.toggle(weekday, for: &schedule) }
}

/// The open editor's draft, and those that the user left with unsaved edits by opening another swim.
struct ScheduleDrafts {
    private(set) var openID: Schedule.ID?
    private var drafts: [ScheduleDraft] = []

    subscript(id: Schedule.ID) -> ScheduleDraft? { drafts.first { $0.id == id } }

    var open: ScheduleDraft? { openID.flatMap { self[$0] } }

    func isEdited(_ id: Schedule.ID) -> Bool { self[id]?.isEdited ?? false }

    /// Opens a schedule, with its unsaved edits if there are any.
    mutating func open(_ schedule: Schedule) {
        drafts.removeAll { !$0.isEdited && $0.id != schedule.id }
        if self[schedule.id] == nil { drafts.append(ScheduleDraft(schedule)) }
        openID = schedule.id
    }

    /// Opens a new schedule. If an earlier one was left unsaved, or the swim of an unsaved edit is no
    /// longer in the list, it opens that instead: nothing else leads back to it.
    mutating func add(_ new: Schedule, listed: Set<Schedule.ID>) {
        open(drafts.first { $0.isEdited && !listed.contains($0.id) }?.schedule ?? new)
    }

    mutating func update(_ draft: ScheduleDraft) {
        if let i = drafts.firstIndex(where: { $0.id == draft.id }) { drafts[i] = draft }
    }

    /// Saved, canceled or deleted.
    mutating func close(_ id: Schedule.ID) {
        drafts.removeAll { $0.id == id }
        if openID == id { openID = nil }
    }

    /// Takes in changes from another device. They never replace what the user has edited.
    mutating func refresh(_ schedules: [Schedule]) {
        drafts = drafts.map { draft in
            guard !draft.isEdited, let new = schedules.first(where: { $0.id == draft.id }), new != draft.schedule else { return draft }
            return ScheduleDraft(new)
        }
    }
}
