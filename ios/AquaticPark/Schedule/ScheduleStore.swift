import Foundation
import Observation

/// The swim sessions the user has planned. They're saved in the App Group, which everything reads, and
/// kept the same as those in the user's iCloud when it's available.
@MainActor @Observable final class ScheduleStore {
    private(set) var sessions: [Schedule] = []

    @ObservationIgnored private var sync: ScheduleSync
    @ObservationIgnored private let cloud: ScheduleCloud?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let scheduleRefresh: () -> Void

    /// `cloud`: nil keeps the schedules on this device only.
    init(cloud: ScheduleCloud?, defaults: UserDefaults = AppGroup.defaults, now: @escaping () -> Date = AppClock.now,
         scheduleRefresh: @escaping () -> Void = ScheduleActivities.scheduleRefresh) {
        self.cloud = cloud; self.defaults = defaults; self.now = now; self.scheduleRefresh = scheduleRefresh
        sync = ScheduleSync.load(defaults)
        sync.adopt(Schedules.load(defaults))
        if let cloud {
            // The app has one store, for as long as it runs, so this is never removed.
            NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                                   object: cloud, queue: .main) { [weak self] note in
                let reason = note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
                MainActor.assumeIsolated { self?.cloudChanged(reason: reason) }
            }
        }
        cloud?.synchronize()
        // The background task isn't registered yet, and iOS stops an app that asks for it before then.
        // The app asks when it first syncs the Live Activities.
        merge(launching: true)
    }

    func save(_ s: Schedule) { sync.save(s, now: now()); merge() }

    func delete(_ id: Schedule.ID) { sync.delete(id, now: now()); merge() }

    /// Takes in what iCloud has for this app, when the app comes back or refreshes in the background.
    func refresh() {
        cloud?.synchronize()
        merge()
    }

    func cloudChanged(reason: Int?) {
        merge(confirmed: reason == NSUbiquitousKeyValueStoreServerChange || reason == NSUbiquitousKeyValueStoreInitialSyncChange)
    }

    private func merge(confirmed: Bool = false, launching: Bool = false) {
        if let cloud {
            let changes = sync.merge(cloud: cloud.dictionaryRepresentation, confirmed: confirmed, now: now())
            for (key, data) in changes.set { cloud.set(data, forKey: key) }
            for key in changes.remove { cloud.removeObject(forKey: key) }
        }
        if sync != ScheduleSync.load(defaults) { sync.save(defaults) }
        let new = sync.schedules(now: now())
        if new != sessions { sessions = new }
        // Compared with what's saved, not with `sessions`, which is still empty at launch.
        guard new != Schedules.load(defaults) else { return }
        Schedules.save(new, to: defaults)
        if !launching { scheduleRefresh() }
    }
}
