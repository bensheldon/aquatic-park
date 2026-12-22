import ActivityKit
import BackgroundTasks
import Foundation

/// Requests, updates and ends the swims' Live Activities, following `SchedulePlanner`. Each one is
/// scheduled ahead with its start time, so it appears even if the app isn't open then.
/// There's no push server, so the app updates their conditions when it gets new data.
@MainActor enum ScheduleActivities {
    /// Runs on launch, when the sessions change, after each refresh and in a background refresh.
    static func sync(feeds: ParsedFeeds, sessions: [Schedule] = Schedules.load(), now: Date = AppClock.now()) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let activities = Activity<SwimActivityAttributes>.activities.filter { $0.activityState == .active || $0.activityState == .pending }
        var log = ScheduleActivityLog.load()
        log.prune(now: now)
        let plan = SchedulePlanner.plan(sessions: sessions, now: now, existing: activities.map(\.attributes.occurrenceID), requested: log.ids)
        // Swims beyond v1/latest.json get their day file.
        let starts = activities.map(\.attributes.start) + plan.request.map(\.occurrence.start)
        let days = await DayFeed.load(DayFeed.needed(for: starts, latest: feeds))
        let fahrenheit = Temperature.fahrenheit(saved: AppGroup.defaults.string(forKey: Temperature.key) ?? "")
        // Before the swim, the conditions predicted for its start; after it starts, the latest. With
        // no push server, the latest only arrive when the app runs (a refresh or background refresh).
        // "Now" and after the start: marked stale an hour after the time of its numbers.
        func content(_ start: Date, appears: Date, current: Bool) -> ActivityContent<ScheduleConditions> {
            let t = SchedulePlanner.conditionsTime(start: start, appears: appears, now: now, current: current)
            let live = current || t > start
            return ActivityContent(state: ScheduleConditions(Glance(at: t, feeds: DayFeed.feeds(at: t, latest: feeds, days: days)), fahrenheit: fahrenheit), staleDate: live ? t + 3600 : start)
        }

        for activity in activities where plan.end.contains(activity.attributes.occurrenceID) {
            // A swim that's over stays on the lock screen a while, as iOS decides. A deleted or
            // changed one goes at once.
            await activity.end(nil, dismissalPolicy: activity.attributes.start <= now ? .default : .immediate)
        }
        for activity in activities where !plan.end.contains(activity.attributes.occurrenceID) {
            let a = activity.attributes
            let new = content(a.start, appears: a.appears ?? a.start, current: a.current ?? false)
            if new.state != activity.content.state { await activity.update(new) }
        }
        for alert in plan.request {
            let o = alert.occurrence
            let attributes = SwimActivityAttributes(occurrenceID: alert.id, label: o.session.label, start: o.start, prep: alert.otherDay,
                                                    current: o.session.currentConditions, appears: alert.startAt ?? now)
            let initial = content(o.start, appears: alert.startAt ?? now, current: o.session.currentConditions)
            let name = o.session.label.isEmpty ? "Schedule" : o.session.label
            let hours = alert.hours == 1 ? "1 hour" : "\(alert.hours) hours"
            let when = alert.otherDay ? "\(SwimActivityAttributes.day(o.start)) at \(Glance.clock(o.start))" : "at \(Glance.clock(o.start))"
            let alertConfig = AlertConfiguration(title: "Starts in \(hours)", body: "\(name) \(when)", sound: .default)
            do {
                if let startAt = alert.startAt {
                    _ = try Activity.request(attributes: attributes, content: initial, pushType: nil,
                                             style: .standard, alertConfiguration: alertConfig,
                                             start: startAt)
                } else {
                    _ = try Activity.request(attributes: attributes, content: initial, pushType: nil)
                }
                log.requested([alert], now: now)
            } catch let error as ActivityAuthorizationError where error == .targetMaximumExceeded || error == .globalMaximumExceeded {
                // iOS is at its limit: the rest wait for the next sync, nearest first.
                break
            } catch {
                print("Schedule Live Activity not requested: \(error)")
            }
        }
        log.save()
    }

    /// The swims (by `ScheduleOccurrence.id`) whose Live Activity the user dismissed before its time
    /// was up, so the Swims tab can offer "Show on lock screen".
    static func dismissedSwims(now: Date = AppClock.now()) -> Set<String> {
        let live = Set(Activity<SwimActivityAttributes>.activities
            .filter { $0.activityState == .active || $0.activityState == .pending }.map(\.attributes.occurrenceID))
        return Set(ScheduleActivityLog.load().dismissed(live: live, now: now).map(ScheduleActivityLog.occurrence(of:)))
    }

    /// "Show on lock screen": asks for a dismissed swim's Live Activity again.
    static func show(_ occurrenceID: String, feeds: ParsedFeeds) async {
        var log = ScheduleActivityLog.load()
        log.forget(occurrence: occurrenceID)
        log.save()
        await sync(feeds: feeds)
    }

    // MARK: - Background refresh

    /// So weekly swims keep getting scheduled when the app isn't opened.
    // Kept from earlier builds: it must match Info.plist and the task iOS already has scheduled.
    nonisolated static let refreshTask = "com.bensheldon.aquaticpark.swims"

    /// Asks iOS for a background refresh in about an hour, while there are swims, so a started
    /// swim's Live Activity gets the latest conditions. iOS decides when it really runs.
    nonisolated static func scheduleRefresh() {
        guard !Schedules.load().isEmpty else { return }
        let r = BGAppRefreshTaskRequest(identifier: refreshTask)
        r.earliestBeginDate = Date(timeIntervalSinceNow: 3600)
        try? BGTaskScheduler.shared.submit(r)
    }

    /// The background refresh: new data, then the Live Activities.
    static func backgroundRefresh() async {
        scheduleRefresh()
        let feeds = await LatestFeed.load(session: .shared)
        await sync(feeds: feeds)
    }
}
