import Foundation

/// This device's copy of every schedule's record, and how it merges with iCloud's. Pure, so tests can
/// give it any time and any iCloud. Each schedule has its own key in iCloud, so devices that change
/// different schedules never replace each other's.
struct ScheduleSync: Codable, Equatable {
    static let keyPrefix = "schedule."

    /// By the schedule's id.
    private(set) var records: [String: ScheduleRecord] = [:]
    /// Those known to be in the iCloud account that this device is signed in to.
    private var synced: Set<String> = []
    /// Those that belong to an account this device has left. They stay here, and don't go to another
    /// account. If iCloud has them again, it's their own account, and they sync again.
    private var held: Set<String> = []

    /// What this build can show, by time of day, as the Clock app sorts alarms.
    func schedules(now: Date) -> [Schedule] {
        Schedules.pruned(records.values.compactMap(\.schedule), now: now).sorted {
            (Self.timeOfDay($0), $0.id.uuidString) < (Self.timeOfDay($1), $1.id.uuidString)
        }
    }

    private static func timeOfDay(_ s: Schedule) -> Int {
        let c = Schedule.calendar.dateComponents([.hour, .minute], from: s.start)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// Takes in schedules saved by builds that didn't sync.
    mutating func adopt(_ schedules: [Schedule]) {
        for s in schedules where records[s.id.uuidString] == nil {
            records[s.id.uuidString] = ScheduleRecord(s, edited: Date(timeIntervalSinceReferenceDate: 0))
        }
    }

    mutating func save(_ schedule: Schedule, now: Date) {
        var schedule = schedule
        let old = records[schedule.id.uuidString]
        // While the editor was open, another device deleted it, or a newer build changed it to
        // something this one can't read. What the user saved becomes a schedule of its own.
        if let old, old.schedule == nil { schedule.id = UUID() }
        let id = schedule.id.uuidString
        records[id] = ScheduleRecord(schedule, edited: Self.stamp(now, after: records[id]), replacing: records[id]) ?? records[id]
    }

    mutating func delete(_ id: Schedule.ID, now: Date) {
        guard let old = records[id.uuidString], old.schedule != nil else { return }
        records[id.uuidString] = ScheduleRecord.deleted(at: Self.stamp(now, after: old))
    }

    /// Later than the version it changes, even if that came from a device whose clock is ahead.
    private static func stamp(_ now: Date, after old: ScheduleRecord?) -> Date { max(now, (old?.edited ?? now) + 0.001) }

    /// What to change in iCloud after a merge, by key.
    struct Changes: Equatable {
        var set: [String: Data] = [:]
        var remove: [String] = []
    }

    /// Merges with what iCloud's storage has on this device. A schedule that's missing there wasn't
    /// deleted: iCloud may not have loaded yet, or be signed out. `confirmed`: the values came from
    /// iCloud's server, so the device is signed in.
    mutating func merge(cloud values: [String: Any], confirmed: Bool, now: Date) -> Changes {
        var cloud: [String: ScheduleRecord] = [:], changes = Changes()
        for (key, value) in values where key.hasPrefix(Self.keyPrefix) {
            guard let data = value as? Data else { continue }
            let record = ScheduleRecord(data: data)
            if record.isExpired(now: now) { changes.remove.append(key) } else { cloud[String(key.dropFirst(Self.keyPrefix.count))] = record }
        }
        records = records.filter { !$0.value.isExpired(now: now) }
        synced.formIntersection(records.keys)
        held.formIntersection(records.keys)

        // Nothing that was in iCloud is there now: the user signed out or switched accounts, maybe
        // while the app was closed.
        if !synced.isEmpty, synced.isDisjoint(with: cloud.keys) {
            held.formUnion(synced)
            synced = []
        }
        held.subtract(cloud.keys)

        for (id, theirs) in cloud {
            records[id] = records[id].map { ScheduleRecord.latest(local: $0, cloud: theirs) } ?? theirs
        }
        for (id, record) in records where !held.contains(id) && cloud[id] != record {
            changes.set[Self.keyPrefix + id] = record.data
        }
        if confirmed { synced = Set(records.keys).subtracting(held) }
        return changes
    }

    static let key = "scheduleSync"
    static func load(_ d: UserDefaults = AppGroup.defaults) -> ScheduleSync {
        d.data(forKey: key).flatMap { try? JSONDecoder().decode(ScheduleSync.self, from: $0) } ?? ScheduleSync()
    }
    func save(_ d: UserDefaults = AppGroup.defaults) {
        if let data = try? JSONEncoder().encode(self) { d.set(data, forKey: Self.key) }
    }
}
