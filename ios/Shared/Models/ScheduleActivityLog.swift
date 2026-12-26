import Foundation

/// The Live Activities the app has asked for, by id, with when each one's time is up. One that's
/// gone before then was dismissed by the user, so the app doesn't ask for it again until the user
/// taps "Show on lock screen". Saved in the App Group.
struct ScheduleActivityLog: Codable, Equatable {
    var ends: [String: Date] = [:]

    var ids: Set<String> { Set(ends.keys) }

    mutating func requested(_ alerts: [ScheduleAlert], now: Date) {
        for a in alerts { ends[a.id] = a.endAt }
    }

    /// The ids asked for, still within their time, that aren't showing or waiting to show.
    func dismissed(live: Set<String>, now: Date) -> Set<String> {
        Set(ends.filter { $0.value > now && !live.contains($0.key) }.keys)
    }

    /// Forgets a swim's Live Activities, so they're asked for again.
    mutating func forget(occurrence: String) {
        ends = ends.filter { !$0.key.hasPrefix(occurrence + "|") }
    }

    /// The swim (`ScheduleOccurrence.id`) an id belongs to.
    static func occurrence(of id: String) -> String {
        id.range(of: "|", options: .backwards).map { String(id[..<$0.lowerBound]) } ?? id
    }

    mutating func prune(now: Date) { ends = ends.filter { $0.value > now } }

    // Kept from earlier builds, so their record of Live Activities carries over.
    static let key = "swimActivityLog"
    static func load(_ d: UserDefaults = AppGroup.defaults) -> ScheduleActivityLog {
        d.data(forKey: key).flatMap { try? JSONDecoder().decode(ScheduleActivityLog.self, from: $0) } ?? ScheduleActivityLog()
    }
    func save(_ d: UserDefaults = AppGroup.defaults) {
        if let data = try? JSONEncoder().encode(self) { d.set(data, forKey: Self.key) }
    }
}
