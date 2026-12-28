import ActivityKit
import BackgroundTasks
import Foundation

/// Requests, updates and ends the swims' Live Activities, following `SchedulePlanner`. Each one is
/// scheduled ahead with its start time, so it appears even if the app isn't open then. iOS can't
/// schedule its end, so the app ends it when it runs, or a little early (see `SchedulePlanner.earlyEnd`).
/// There's no push server, so the app updates their conditions when it gets new data. Nothing else
/// can: reloading a widget's timeline doesn't run the app or touch Live Activities.
@MainActor enum ScheduleActivities {
    private typealias SwimActivity = Activity<SwimActivityAttributes>

    /// Whether the user allows Live Activities. The UI board, which has none, says yes.
    static var allowed: () -> Bool = { ActivityAuthorizationInfo().areActivitiesEnabled }

    /// The last run asked for. Each waits for the one before it, so two never ask for the same Live
    /// Activity or save over each other's log.
    private static var last: Task<Void, Never>?

    /// Runs when the app opens or comes back, when the schedules change, after each refresh, in a
    /// background refresh, and, while the app is open, when a Live Activity should appear or end.
    static func sync(feeds: ParsedFeeds) async { await enqueue(feeds: feeds, show: nil) }

    /// "Show on lock screen": asks again for the swim's Live Activity that should be showing now.
    static func show(_ occurrenceID: String, feeds: ParsedFeeds) async { await enqueue(feeds: feeds, show: occurrenceID) }

    private static func enqueue(feeds: ParsedFeeds, show: String?) async {
        let before = last
        let run = Task { await before?.value; await self.run(feeds: feeds, show: show) }
        last = run
        await run.value
    }

    private static func run(feeds given: ParsedFeeds, show: String?) async {
        let sessions = Schedules.load(), now = AppClock.now()
        var log = ScheduleActivityLog.load()
        guard allowed() else {
            // iOS removed them all, not the user one by one, so none counts as cleared.
            log = ScheduleActivityLog(); log.save()
            return
        }
        defer { scheduleRefresh() }
        log.prune(now: now)
        if let show {
            let cleared = SchedulePlanner.cleared(sessions: sessions, now: now, listed: listedIDs(), log: log)
            log.forget(cleared.filter { $0.occurrence.id == show }.map(\.id))
        }

        // Before the first refresh, the store is still empty.
        let feeds = given.current?.isEmpty ?? true ? LatestFeed.saved() : given
        let hasData = !(feeds.current?.isEmpty ?? true)
        var days: [String: ParsedFeeds] = [:]
        let fahrenheit = Temperature.fahrenheit(saved: AppGroup.defaults.string(forKey: Temperature.key) ?? "")
        // Before the swim, the conditions predicted for its start; after it starts, the latest. With
        // no push server, the latest only arrive when the app runs (a refresh or background refresh).
        // "Now" and after the start: marked stale an hour after the time of its numbers.
        func content(_ start: Date, appears: Date, current: Bool) -> ActivityContent<ScheduleConditions> {
            let t = SchedulePlanner.conditionsTime(start: start, appears: appears, now: now, current: current)
            let live = current || t > start
            let f = DayFeed.feeds(at: t, latest: feeds, days: days)
            return ActivityContent(state: ScheduleConditions(Glance(at: t, feeds: f, now: now), fahrenheit: fahrenheit, statusDate: f.cityStatusDate), staleDate: live ? t + 3600 : start)
        }
        // Ends preparatory ones that are close to the start, but keeps them on the lock screen until then.
        func endEarly() async {
            let showing = SwimActivity.activities.filter { isLive($0) }
            for alert in SchedulePlanner.toEndEarly(sessions: sessions, now: now, existing: showing.map(\.attributes.occurrenceID), log: log) {
                // Ending one that's still waiting would cancel it.
                for activity in showing where activity.attributes.occurrenceID == alert.id && activity.activityState != .pending {
                    log.endedEarly.insert(alert.id); log.save()
                    let a = activity.attributes
                    await activity.end(hasData ? content(a.start, appears: a.appears ?? a.start, current: a.current ?? false) : nil,
                                       dismissalPolicy: .after(a.start))
                }
            }
        }

        // Live ones first, so if there are two of one, a live one stays. Earlier builds could ask twice.
        var activities: [SwimActivity] = []
        for activity in SwimActivity.activities.filter({ isLive($0) }) + SwimActivity.activities.filter({ $0.activityState == .ended }) {
            if activities.contains(where: { $0.attributes.occurrenceID == activity.attributes.occurrenceID }) {
                await activity.end(nil, dismissalPolicy: .immediate)
            } else {
                activities.append(activity)
            }
        }
        let live = activities.filter { isLive($0) }
        for activity in live { log.found(activity.attributes.occurrenceID, appears: activity.attributes.appears ?? now) }
        let plan = SchedulePlanner.plan(sessions: sessions, now: now, existing: live.map(\.attributes.occurrenceID),
                                        ended: activities.filter { !isLive($0) }.map(\.attributes.occurrenceID), log: log)

        // What ends comes first, before anything that waits for the network.
        log.forget(plan.end)
        log.save()
        for activity in activities where plan.end.contains(activity.attributes.occurrenceID) {
            // A swim that's over stays on the lock screen a while, as iOS decides. One that's deleted,
            // changed or handed over goes at once.
            await activity.end(nil, dismissalPolicy: plan.over.contains(activity.attributes.occurrenceID) ? .default : .immediate)
        }
        await endEarly()

        // Swims beyond v1/latest.json get their day file.
        let kept = live.filter { !plan.end.contains($0.attributes.occurrenceID) && !log.endedEarly.contains($0.attributes.occurrenceID) }
        days = await DayFeed.load(DayFeed.needed(for: kept.map(\.attributes.start) + plan.request.map(\.occurrence.start), latest: feeds))
        for activity in kept where hasData {
            let a = activity.attributes
            let new = content(a.start, appears: a.appears ?? a.start, current: a.current ?? false)
            if new.state != activity.content.state { await activity.update(new) }
        }
        request(plan.request, now: now, log: &log, content: content)
        log.save()
        // Again, for those whose swim's own was only just scheduled.
        await endEarly()
    }

    private static func request(_ alerts: [ScheduleAlert], now: Date, log: inout ScheduleActivityLog,
                                content: (Date, Date, Bool) -> ActivityContent<ScheduleConditions>) {
        for alert in alerts {
            let o = alert.occurrence
            let attributes = SwimActivityAttributes(occurrenceID: alert.id, label: o.session.label, start: o.start, prep: alert.otherDay,
                                                    current: alert.current, appears: alert.startAt ?? now)
            let initial = content(o.start, alert.startAt ?? now, alert.current)
            let name = o.session.label.isEmpty ? Schedule.defaultName : o.session.label
            let hours = alert.hours == 1 ? "1 hour" : "\(alert.hours) hours"
            let when = alert.otherDay ? "\(SwimActivityAttributes.day(o.start)) at \(Glance.clock(o.start))" : "at \(Glance.clock(o.start))"
            let alertConfig = alert.hours == 0
                ? AlertConfiguration(title: "Starting now", body: "\(name) at \(Glance.clock(o.start))", sound: .default)
                : AlertConfiguration(title: "Starts in \(hours)", body: "\(name) \(when)", sound: .default)
            do {
                if let startAt = alert.startAt {
                    _ = try SwimActivity.request(attributes: attributes, content: initial, pushType: nil,
                                                 style: .standard, alertConfiguration: alertConfig,
                                                 start: startAt)
                } else {
                    _ = try SwimActivity.request(attributes: attributes, content: initial, pushType: nil)
                }
                log.requested([alert], now: now)
            } catch let error as ActivityAuthorizationError where error == .targetMaximumExceeded || error == .globalMaximumExceeded {
                // iOS is at its limit: the rest wait for the next sync, nearest first.
                break
            } catch {
                print("Schedule Live Activity not requested: \(error)")
            }
        }
    }

    /// On screen or waiting to be. A stale one is still on screen: only its numbers are old.
    private static func isLive(_ a: SwimActivity) -> Bool { [.active, .pending, .stale].contains(a.activityState) }

    /// The ids iOS lists, in any state.
    private static func listedIDs() -> Set<String> { Set(SwimActivity.activities.map(\.attributes.occurrenceID)) }

    /// What the Schedule tab needs to know about the lock screen, as of when it last looked.
    struct Snapshot {
        var allowed = false
        var listed: Set<String> = []
        var log = ScheduleActivityLog()

        /// The swims at the top of the list: started, with their own Live Activity still due.
        func running(_ sessions: [Schedule], now: Date) -> [ScheduleOccurrence] {
            allowed ? SchedulePlanner.running(sessions: sessions, now: now, log: log) : []
        }
        /// The swims (by `ScheduleOccurrence.id`) that offer "Show on lock screen".
        func cleared(_ sessions: [Schedule], now: Date) -> Set<String> {
            allowed ? Set(SchedulePlanner.cleared(sessions: sessions, now: now, listed: listed, log: log).map(\.occurrence.id)) : []
        }
    }
    static func snapshot() -> Snapshot { Snapshot(allowed: allowed(), listed: listedIDs(), log: .load()) }

    // MARK: - Background refresh

    /// So weekly swims keep getting scheduled when the app isn't opened.
    // Kept from earlier builds: it must match Info.plist and the task iOS already has scheduled.
    nonisolated static let refreshTask = "com.bensheldon.aquaticpark.swims"

    /// Asks iOS for the next background refresh, while there are schedules: in 15 minutes while
    /// a Live Activity shows current conditions, otherwise an hour, or when one can be ended early
    /// (see `SchedulePlanner.refreshInterval`). That's the earliest it may run; iOS decides when it
    /// really does, and may wait much longer.
    nonisolated static func scheduleRefresh() {
        let sessions = Schedules.load()
        guard !sessions.isEmpty else { return }
        let r = BGAppRefreshTaskRequest(identifier: refreshTask)
        r.earliestBeginDate = Date(timeIntervalSinceNow: SchedulePlanner.refreshInterval(sessions: sessions, now: Date()))
        try? BGTaskScheduler.shared.submit(r)
    }

    /// The background refresh. The current and tide are predictions, so the Live Activities are
    /// always brought up to this moment from the data already saved. The API publishes hourly,
    /// so it's asked again only when the saved copy is over 50 minutes old; if that fails, the
    /// saved copy is used.
    static func backgroundRefresh() async {
        scheduleRefresh()
        let saved = LatestFeed.saved()
        let age = saved.updatedAt.map { Date().timeIntervalSince($0) } ?? .infinity
        var feeds = age > 50 * 60 ? await LatestFeed.load(session: .shared) : saved
        if feeds.current == nil { feeds = saved }
        await sync(feeds: feeds)
    }
}
