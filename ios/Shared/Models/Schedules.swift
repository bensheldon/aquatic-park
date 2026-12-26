import Foundation

/// The saved swim sessions: JSON in the App Group, so the widget extension can read them too.
/// Uninstalling the app deletes them, because iOS removes the App Group with the last app in it.
enum Schedules {
    // The saved key stays "swimSessions" so schedules saved by earlier builds load.
    static let key = "swimSessions"

    /// A copy of saved data that had a schedule the app couldn't read, kept rather than lost.
    static let unreadableKey = "swimSessions.unreadable"

    /// Each schedule is read on its own, so one that can't be read doesn't lose the others.
    static func load(_ defaults: UserDefaults = AppGroup.defaults) -> [Schedule] {
        guard let data = defaults.data(forKey: key) else { return [] }
        if let all = try? JSONDecoder().decode([Schedule].self, from: data) { return all }
        let items = (try? JSONSerialization.jsonObject(with: data)) as? [Any] ?? []
        return items.compactMap { item in
            (try? JSONSerialization.data(withJSONObject: item)).flatMap { try? JSONDecoder().decode(Schedule.self, from: $0) }
        }
    }

    /// Drops one-time swims that started over a day ago: they can't happen again.
    static func pruned(_ sessions: [Schedule], now: Date) -> [Schedule] {
        sessions.filter { $0.repeats || $0.start >= now - 86400 }
    }

    /// Before saving over data that has a schedule the app couldn't read, keeps a copy of it, so a
    /// reading failure never loses what was saved.
    static func save(_ sessions: [Schedule], to defaults: UserDefaults = AppGroup.defaults) {
        if let old = defaults.data(forKey: key), (try? JSONDecoder().decode([Schedule].self, from: old)) == nil,
           defaults.data(forKey: unreadableKey) == nil {
            defaults.set(old, forKey: unreadableKey)
        }
        if let data = try? JSONEncoder().encode(sessions) { defaults.set(data, forKey: key) }
    }
}
