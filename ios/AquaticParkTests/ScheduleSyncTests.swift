import XCTest
@testable import AquaticPark

/// Keeping schedules the same on each of the user's devices, with a made-up iCloud between them.
@MainActor final class ScheduleSyncTests: XCTestCase {
    private let now = Date()

    private func swim(_ label: String, weekdays: Set<Int> = [2, 4]) -> Schedule {
        Schedule(label: label, start: Date(timeIntervalSince1970: 1_767_283_200), weekdays: weekdays)
    }

    /// The iCloud account's own copy.
    private final class Account { var values: [String: Any] = [:] }

    /// One device's copy of iCloud's storage. It takes and sends changes only in `exchange`.
    private final class FakeCloud: ScheduleCloud {
        var values: [String: Any] = [:]
        var changed: Set<String> = []
        var writes = 0
        var dictionaryRepresentation: [String: Any] { values }
        func set(_ data: Data?, forKey key: String) { values[key] = data; changed.insert(key); writes += 1 }
        func removeObject(forKey key: String) { values[key] = nil; changed.insert(key); writes += 1 }
        func synchronize() -> Bool { true }
    }

    /// A device: its App Group, its copy of iCloud's storage, and its running app.
    @MainActor private final class Device {
        let cloud = FakeCloud(), defaults: UserDefaults, suite = "ScheduleSyncTests.\(UUID().uuidString)"
        private(set) var store: ScheduleStore!
        var clock: Date
        /// How many times the app asked iOS for a background refresh.
        private(set) var refreshRequests = 0

        init(clock: Date, saved: [Schedule] = [], hasCloud: Bool = true) {
            self.clock = clock
            defaults = UserDefaults(suiteName: suite)!
            if !saved.isEmpty { Schedules.save(saved, to: defaults) }
            launch(hasCloud: hasCloud)
        }
        func launch(hasCloud: Bool = true) {
            store = ScheduleStore(cloud: hasCloud ? cloud : nil, defaults: defaults, now: { [unowned self] in clock },
                                  scheduleRefresh: { [unowned self] in refreshRequests += 1 })
        }
        /// Goes online. As iCloud does, the last value sent for a key replaces the one there, but on
        /// the first exchange the account's values win.
        func exchange(_ account: Account, first: Bool = false) {
            for key in cloud.changed where !(first && account.values[key] != nil) { account.values[key] = cloud.values[key] }
            cloud.changed = []
            cloud.values = account.values
            store.cloudChanged(reason: first ? NSUbiquitousKeyValueStoreInitialSyncChange : NSUbiquitousKeyValueStoreServerChange)
            for key in cloud.changed { account.values[key] = cloud.values[key] }
            cloud.changed = []
        }
        func switchAccount(to account: Account?) {
            cloud.values = account?.values ?? [:]; cloud.changed = []
            store.cloudChanged(reason: NSUbiquitousKeyValueStoreAccountChange)
        }
        var labels: [String] { store.sessions.map(\.label).sorted() }
        deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }
    }

    /// Each device goes online twice, so each sees what the other sent.
    private func settle(_ devices: Device..., in account: Account) {
        for _ in 0..<2 { for d in devices { d.exchange(account) } }
    }

    /// Two devices that already share one schedule.
    private func pair(_ s: Schedule) -> (Device, Device, Account) {
        let account = Account(), a = Device(clock: now), b = Device(clock: now)
        a.exchange(account, first: true); b.exchange(account, first: true)
        a.store.save(s)
        settle(a, b, in: account)
        XCTAssertEqual(b.store.sessions, [s])
        return (a, b, account)
    }

    // MARK: - First sync

    func testTheFirstSyncKeepsTheSchedulesOfBothDevices() {
        let account = Account()
        let a = Device(clock: now, saved: [swim("A")]), b = Device(clock: now, saved: [swim("B")])
        a.exchange(account, first: true); b.exchange(account, first: true)
        settle(a, b, in: account)
        XCTAssertEqual(a.labels, ["A", "B"])
        XCTAssertEqual(b.labels, ["A", "B"])
    }

    func testSchedulesFromAnEarlierBuildGoToICloudOnTheFirstLaunch() {
        let a = Device(clock: now, saved: [swim("A"), swim("B")])
        XCTAssertEqual(a.cloud.values.count, 2)
        XCTAssertEqual(a.labels, ["A", "B"])
    }

    func testAPhoneSetUpFromABackupTakesTheEditedVersion() {
        // Both have the same schedule from an earlier build, and one changed it since.
        let account = Account(), s = swim("Old")
        let a = Device(clock: now, saved: [s]), b = Device(clock: now, saved: [s])
        var edited = s; edited.label = "Edited"
        a.store.save(edited)
        a.exchange(account, first: true); b.exchange(account, first: true)
        settle(a, b, in: account)
        XCTAssertEqual(a.labels, ["Edited"])
        XCTAssertEqual(b.labels, ["Edited"])
    }

    // MARK: - Merging

    func testSchedulesAddedOfflineOnTwoDevicesAreBothKept() {
        let (a, b, account) = pair(swim("Shared"))
        a.store.save(swim("A")); b.store.save(swim("B"))
        settle(a, b, in: account)
        XCTAssertEqual(a.labels, ["A", "B", "Shared"])
        XCTAssertEqual(b.labels, ["A", "B", "Shared"])
    }

    func testTheLatestEditWinsWhicheverArrivesLast() {
        for olderArrivesLast in [true, false] {
            let s = swim("Shared"), (a, b, account) = pair(s)
            var older = s, newer = s
            older.label = "Older"; newer.label = "Newer"
            a.clock = now + 60; b.clock = now + 120
            a.store.save(older); b.store.save(newer)
            if olderArrivesLast { settle(b, a, in: account) } else { settle(a, b, in: account) }
            XCTAssertEqual(a.labels, ["Newer"])
            XCTAssertEqual(b.labels, ["Newer"])
        }
    }

    func testADeletionReachesADeviceThatWasOffline() {
        let s = swim("Shared"), (a, b, account) = pair(s)
        a.store.delete(s.id)
        a.exchange(account)
        b.clock = now + 90 * 86400
        b.launch()
        settle(b, a, in: account)
        XCTAssertEqual(a.labels, [])
        XCTAssertEqual(b.labels, [])
    }

    func testADeletionThatArrivedWhileTheAppWasClosedLeavesTheSavedCopy() {
        // Live Activities read the saved copy.
        let s = swim("Shared"), (a, b, account) = pair(s)
        a.store.delete(s.id)
        a.exchange(account)
        b.cloud.values = account.values
        b.launch()
        XCTAssertEqual(Schedules.load(b.defaults), [])
    }

    func testADeletionWinsOverAnEditMadeOffline() {
        for editIsLater in [true, false] {
            let s = swim("Shared"), (a, b, account) = pair(s)
            var edited = s; edited.label = "Edited"
            a.clock = now + 60; b.clock = now + (editIsLater ? 120 : 30)
            a.store.delete(s.id); b.store.save(edited)
            settle(a, b, in: account)
            XCTAssertEqual(a.labels, [])
            XCTAssertEqual(b.labels, [])
        }
    }

    func testSavingAScheduleThatAnotherDeviceDeletedMeanwhileAddsIt() {
        // The editor was open when the deletion arrived.
        let s = swim("Shared"), (a, b, account) = pair(s)
        a.store.delete(s.id)
        settle(a, b, in: account)
        b.store.save(s)
        settle(b, a, in: account)
        XCTAssertEqual(a.labels, ["Shared"])
        XCTAssertNotEqual(a.store.sessions.first?.id, s.id)
    }

    func testAnEditOfAVersionFromADeviceWhoseClockIsAheadStillWins() {
        let s = swim("Shared"), (a, b, account) = pair(s)
        var first = s, second = s
        first.label = "Clock ahead"; second.label = "Edited after"
        a.clock = now + 30 * 86400
        a.store.save(first)
        settle(a, b, in: account)
        b.store.save(second)
        settle(b, a, in: account)
        XCTAssertEqual(a.labels, ["Edited after"])
        XCTAssertEqual(b.labels, ["Edited after"])
    }

    func testDevicesThatAgreeStopWriting() {
        let (a, b, account) = pair(swim("Shared"))
        let writes = a.cloud.writes + b.cloud.writes
        settle(a, b, in: account)
        a.launch(); b.launch()
        XCTAssertEqual(a.cloud.writes + b.cloud.writes, writes)
    }

    func testPastOneTimeSwimsAndOldDeletionsLeaveICloud() {
        let account = Account(), a = Device(clock: now), weekly = swim("Weekly"), deleted = swim("Deleted")
        a.store.save(weekly); a.store.save(deleted); a.store.save(Schedule(label: "Once", start: now + 3600))
        a.store.delete(deleted.id)
        a.exchange(account, first: true)
        XCTAssertEqual(account.values.count, 3)
        a.clock = now + 31 * 86400
        a.exchange(account)
        XCTAssertEqual(account.values.count, 2)
        a.clock = now + 366 * 86400
        a.exchange(account)
        XCTAssertEqual(account.values.count, 1)
        XCTAssertEqual(a.labels, ["Weekly"])
    }

    // MARK: - Newer builds

    /// Changes the account's saved JSON for a schedule, as a newer build might.
    private func newerBuild(_ account: Account, _ id: UUID, _ change: (inout [String: Any]) -> Void) throws {
        let key = ScheduleSync.keyPrefix + id.uuidString
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(account.values[key] as? Data)) as? [String: Any])
        change(&json)
        account.values[key] = try JSONSerialization.data(withJSONObject: json)
    }

    func testFieldsFromANewerBuildSurviveAnEdit() throws {
        let s = swim("Shared"), (a, b, account) = pair(s)
        try newerBuild(account, s.id) { $0["distance"] = 1500; $0["edited"] = ($0["edited"] as! Double) + 1 }
        b.exchange(account)
        var edited = s; edited.label = "Edited"
        b.clock = now + 60
        b.store.save(edited)
        settle(b, a, in: account)
        XCTAssertEqual(a.labels, ["Edited"])
        try newerBuild(account, s.id) { XCTAssertEqual($0["distance"] as? Int, 1500) }
    }

    func testAScheduleThisBuildCantReadIsLeftAsItIs() throws {
        let s = swim("Shared"), (_, b, account) = pair(s)
        try newerBuild(account, s.id) { $0["start"] = "sunrise"; $0["edited"] = ($0["edited"] as! Double) + 1 }
        let key = ScheduleSync.keyPrefix + s.id.uuidString, saved = account.values[key] as? Data
        b.exchange(account)
        XCTAssertEqual(b.labels, [])
        // Not even by an editor that was already open.
        b.store.save(s)
        b.exchange(account)
        XCTAssertEqual(account.values[key] as? Data, saved)
        XCTAssertEqual(b.labels, ["Shared"])
        // Nor by one that isn't JSON at all.
        account.values[key] = Data("v9".utf8)
        b.exchange(account)
        b.launch()
        b.exchange(account)
        XCTAssertEqual(account.values[key] as? Data, Data("v9".utf8))
    }

    // MARK: - Without iCloud, and other accounts

    func testSchedulesWorkWithoutICloudAndGoUpLater() {
        let a = Device(clock: now, hasCloud: false), s = swim("A")
        a.store.save(s); a.store.save(swim("B")); a.store.delete(s.id)
        a.launch(hasCloud: false)
        XCTAssertEqual(a.labels, ["B"])
        XCTAssertEqual(Schedules.load(a.defaults).map(\.label), ["B"])
        let account = Account(), b = Device(clock: now)
        a.launch()
        a.exchange(account, first: true); b.exchange(account, first: true)
        XCTAssertEqual(b.labels, ["B"])
    }

    func testSigningOutKeepsTheSchedulesAndSigningBackInSyncsThem() {
        let s = swim("Shared"), (a, b, account) = pair(s)
        a.switchAccount(to: nil)
        XCTAssertEqual(a.labels, ["Shared"])
        var edited = s; edited.label = "Edited signed out"
        a.clock = now + 60
        a.store.save(edited)
        a.switchAccount(to: account)
        a.exchange(account)
        settle(a, b, in: account)
        XCTAssertEqual(b.labels, ["Edited signed out"])
    }

    func testAnotherAccountDoesntGetTheFirstAccountsSchedules() {
        for closed in [false, true] {
            let (a, _, _) = pair(swim("First account")), other = Account(), c = Device(clock: now)
            c.exchange(other, first: true); c.store.save(swim("Second account")); c.exchange(other)
            a.switchAccount(to: nil)
            if closed {
                // Signed in while the app wasn't running.
                a.cloud.values = other.values
                a.launch()
            } else {
                a.switchAccount(to: other)
            }
            settle(a, c, in: other)
            XCTAssertEqual(a.labels, ["First account", "Second account"])
            XCTAssertEqual(c.labels, ["Second account"])
            // A schedule added now goes to the account that's signed in.
            a.store.save(swim("New"))
            settle(a, c, in: other)
            XCTAssertEqual(c.labels, ["New", "Second account"])
        }
    }

    // MARK: - Background refresh

    /// iOS stops an app that asks before its background task is registered, which SwiftUI does only
    /// after the store is created.
    func testLaunchingDoesNotAskForABackgroundRefreshEvenIfTheSchedulesChanged() {
        let past = Schedule(label: "Past", start: now - 3 * 86400)
        let a = Device(clock: now, saved: [swim("Weekly"), past])
        XCTAssertEqual(Schedules.load(a.defaults).map(\.label), ["Weekly"])
        XCTAssertEqual(a.refreshRequests, 0)
        a.store.save(swim("New"))
        XCTAssertEqual(a.refreshRequests, 1)
    }

    // MARK: - Live Activities

    func testAScheduleMovedOnAnotherDeviceReplacesItsLiveActivities() {
        let start = now + 3 * 3600
        let s = Schedule(label: "Swim", start: start, hoursBefore: [1]), (a, b, account) = pair(s)
        let before = SchedulePlanner.plan(sessions: Schedules.load(b.defaults), now: now, existing: []).request.map(\.id)
        var moved = s; moved.start = start + 3600
        a.store.save(moved)
        settle(a, b, in: account)
        let plan = SchedulePlanner.plan(sessions: Schedules.load(b.defaults), now: now, existing: before)
        XCTAssertEqual(Set(plan.end), Set(before))
        XCTAssertEqual(plan.request.count, 2)
        a.store.delete(s.id)
        settle(a, b, in: account)
        XCTAssertEqual(SchedulePlanner.plan(sessions: Schedules.load(b.defaults), now: now, existing: before).end.count, 2)
    }
}
