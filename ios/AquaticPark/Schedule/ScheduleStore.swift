import Foundation
import Observation

/// The swim sessions the user has planned, saved in the App Group.
@MainActor @Observable final class ScheduleStore {
    var sessions: [Schedule] = Schedules.pruned(Schedules.load(), now: AppClock.now()) {
        didSet { Schedules.save(sessions); ScheduleActivities.scheduleRefresh() }
    }

    func save(_ s: Schedule) {
        if let i = sessions.firstIndex(where: { $0.id == s.id }) { sessions[i] = s } else { sessions.append(s) }
        sessions.sort { Self.sortKey($0) < Self.sortKey($1) }
    }

    func delete(_ id: Schedule.ID) { sessions.removeAll { $0.id == id } }

    /// By time of day, as the Clock app sorts alarms.
    private static func sortKey(_ s: Schedule) -> Int {
        let c = Schedule.calendar.dateComponents([.hour, .minute], from: s.start)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}
