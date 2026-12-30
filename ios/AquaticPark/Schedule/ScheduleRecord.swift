import Foundation

/// One schedule as it's saved in iCloud: the schedule's own JSON, plus when it was edited and
/// whether it was deleted. It keeps the JSON as it came, so what a newer build saved isn't lost.
struct ScheduleRecord: Codable, Equatable {
    let data: Data

    private var json: [String: Any]? { (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] }

    init(data: Data) { self.data = data }

    /// A schedule that was just added or edited, as a change to `old`. It writes only the fields that
    /// changed, so it keeps those it doesn't know, or can't fully read.
    init?(_ schedule: Schedule, edited: Date, replacing old: ScheduleRecord? = nil) {
        guard let new = Self.fields(schedule) else { return nil }
        let before = old?.schedule.flatMap(Self.fields) ?? [:]
        var json = old?.json ?? [:]
        for (key, value) in new where json[key] == nil || !(value as AnyObject).isEqual(before[key]) { json[key] = value }
        json["edited"] = edited.timeIntervalSinceReferenceDate
        self.init(json: json)
    }

    /// What stays of a deleted schedule, so other devices delete it too.
    static func deleted(at date: Date) -> ScheduleRecord? {
        ScheduleRecord(json: ["deleted": true, "edited": date.timeIntervalSinceReferenceDate])
    }

    private init?(json: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: json, options: .sortedKeys) else { return nil }
        self.data = data
    }

    private static func fields(_ schedule: Schedule) -> [String: Any]? {
        // Sorted, because a Set's order would make unchanged days look like a change.
        guard var json = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(schedule))) as? [String: Any] else { return nil }
        json["weekdays"] = schedule.weekdays.sorted()
        return json
    }

    /// The schedule, or nil if it was deleted or this build can't read it.
    var schedule: Schedule? { isDeleted ? nil : try? JSONDecoder().decode(Schedule.self, from: data) }
    var isDeleted: Bool { json?["deleted"] as? Bool ?? false }
    /// Long ago for schedules from builds that didn't save it, so any edit since is later.
    var edited: Date { Date(timeIntervalSinceReferenceDate: json?["edited"] as? Double ?? 0) }

    /// Which of two versions of a schedule to keep. Every device picks the same one, whatever order
    /// they arrive in: a deletion, then the latest edit. Two edits at the same moment differ only
    /// in their bytes, so those decide.
    static func latest(local: ScheduleRecord, cloud: ScheduleRecord) -> ScheduleRecord {
        // Not even JSON: a newer build's, so it stays.
        if cloud.json == nil { return cloud }
        if local.json == nil { return local }
        // Nothing brings a deleted schedule back, so clocks don't matter here.
        if local.isDeleted != cloud.isDeleted { return local.isDeleted ? local : cloud }
        if local.edited != cloud.edited { return local.edited > cloud.edited ? local : cloud }
        return local.data.lexicographicallyPrecedes(cloud.data) ? cloud : local
    }

    /// Every device drops these, from iCloud too, which holds at most 1,024 keys: a one-time swim a month after it, and
    /// a deletion after a year. A device that was offline for longer could bring a deleted one back.
    func isExpired(now: Date) -> Bool {
        if isDeleted { return edited < now - 365 * 86400 }
        guard let schedule else { return false }
        return !schedule.repeats && schedule.start < now - 30 * 86400
    }
}
