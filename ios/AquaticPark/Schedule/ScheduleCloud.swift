import Foundation

/// The parts of iCloud key-value storage that schedules use, so tests can stand in for it.
protocol ScheduleCloud: AnyObject {
    var dictionaryRepresentation: [String: Any] { get }
    func set(_ data: Data?, forKey key: String)
    func removeObject(forKey key: String)
    @discardableResult func synchronize() -> Bool
}

extension NSUbiquitousKeyValueStore: ScheduleCloud {}
