import Foundation

/// The Live Activities the app has asked for, by id. iOS doesn't say when the user clears one: it's
/// just gone. So the app remembers what it asked for, and forgets those it ends itself. One that's
/// gone before its time was cleared by the user, and the app doesn't ask for it again until the user
/// taps "Show on lock screen" (see `SchedulePlanner.cleared`). Saved in the App Group.
struct ScheduleActivityLog: Codable, Equatable {
    /// When each one's time is up. After that it's forgotten.
    var ends: [String: Date] = [:]
    /// When each one appeared, or will. Builds before this one didn't save it.
    var appeared: [String: Date] = [:]
    /// Those the app ended early, which stay on the lock screen until the start.
    var endedEarly: Set<String> = []

    var ids: Set<String> { Set(ends.keys) }

    init() {}
    private enum CodingKeys: String, CodingKey { case ends, appeared, endedEarly }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ends = try c.decode([String: Date].self, forKey: .ends)
        // Not in logs saved by earlier builds.
        appeared = try c.decodeIfPresent([String: Date].self, forKey: .appeared) ?? [:]
        endedEarly = try c.decodeIfPresent(Set<String>.self, forKey: .endedEarly) ?? []
    }

    mutating func requested(_ alerts: [ScheduleAlert], now: Date) {
        for a in alerts { ends[a.id] = a.endAt; appeared[a.id] = a.startAt ?? now; endedEarly.remove(a.id) }
    }

    /// One that iOS lists was certainly asked for, so this fills in what an earlier build didn't save.
    mutating func found(_ id: String, appears: Date) {
        if appeared[id] == nil { appeared[id] = appears }
        if ends[id] == nil { ends[id] = appears + TimeInterval(SchedulePlanner.totalHours * 3600) }
    }

    /// Forgets Live Activities, so they can be asked for again.
    mutating func forget(_ ids: some Sequence<String>) {
        for id in ids { ends[id] = nil; appeared[id] = nil; endedEarly.remove(id) }
    }

    /// The swim (`ScheduleOccurrence.id`) an id belongs to.
    static func occurrence(of id: String) -> String {
        id.range(of: "|", options: .backwards).map { String(id[..<$0.lowerBound]) } ?? id
    }

    mutating func prune(now: Date) { forget(ends.filter { $0.value <= now }.map(\.key)) }

    // Kept from earlier builds, so their record of Live Activities carries over.
    static let key = "swimActivityLog"
    static func load(_ d: UserDefaults = AppGroup.defaults) -> ScheduleActivityLog {
        d.data(forKey: key).flatMap { try? JSONDecoder().decode(ScheduleActivityLog.self, from: $0) } ?? ScheduleActivityLog()
    }
    func save(_ d: UserDefaults = AppGroup.defaults) {
        if let data = try? JSONEncoder().encode(self) { d.set(data, forKey: Self.key) }
    }
}
