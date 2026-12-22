import ActivityKit
import BackgroundTasks
import Foundation

/// Requests, updates and ends the swims' Live Activities, following `SwimPlanner`. Each one is
/// scheduled to start 4 hours before its swim, so it appears even if the app isn't open then.
/// There's no push server, so the app updates their conditions when it gets new data.
@MainActor enum SwimActivities {
    /// Runs on launch, when the sessions change, after each refresh and in a background refresh.
    static func sync(feeds: ParsedFeeds, sessions: [SwimSession] = SwimSessions.load(), now: Date = AppClock.now()) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let lead = SwimPlanner.leadHours()
        var activities = Activity<SwimActivityAttributes>.activities.filter { $0.activityState == .active || $0.activityState == .pending }
        // The user changed how long before a swim it appears: the ones still waiting are rescheduled.
        for activity in activities where activity.activityState == .pending && activity.attributes.leadHours != lead {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        activities.removeAll { $0.activityState == .pending && $0.attributes.leadHours != lead }
        let plan = SwimPlanner.plan(sessions: sessions, now: now, existing: activities.map(\.attributes.occurrenceID), leadHours: lead)
        // Swims beyond v1/latest.json get their day file.
        let starts = activities.map(\.attributes.start) + plan.request.map(\.occurrence.start)
        let days = await DayFeed.load(DayFeed.needed(for: starts, latest: feeds))
        let fahrenheit = Temperature.fahrenheit(saved: AppGroup.defaults.string(forKey: Temperature.key) ?? "")
        // Before the swim, the conditions predicted for its start; after it starts, the latest. With
        // no push server, the latest only arrive when the app runs (a refresh or background refresh).
        func content(_ start: Date) -> ActivityContent<SwimConditions> {
            let t = SwimPlanner.conditionsTime(start: start, now: now)
            return ActivityContent(state: SwimConditions(Glance(at: t, feeds: DayFeed.feeds(at: t, latest: feeds, days: days)), fahrenheit: fahrenheit), staleDate: t > start ? t + 3600 : start)
        }

        for activity in activities where plan.end.contains(activity.attributes.occurrenceID) {
            // A swim that's over stays on the lock screen a while, as iOS decides. A deleted or
            // changed one goes at once.
            await activity.end(nil, dismissalPolicy: activity.attributes.start <= now ? .default : .immediate)
        }
        for activity in activities where !plan.end.contains(activity.attributes.occurrenceID) {
            let new = content(activity.attributes.start)
            if new.state != activity.content.state { await activity.update(new) }
        }
        for (o, startAt) in plan.request {
            let attributes = SwimActivityAttributes(occurrenceID: o.id, label: o.session.label, start: o.start, leadHours: lead)
            do {
                if let startAt {
                    _ = try Activity.request(attributes: attributes, content: content(o.start), pushType: nil,
                                             style: .standard, alertConfiguration: AlertConfiguration(title: "Swim in \(lead == 1 ? "1 hour" : "\(lead) hours")", body: "\(o.session.label.isEmpty ? "Swim" : o.session.label) at \(Glance.clock(o.start))", sound: .default),
                                             start: startAt)
                } else {
                    _ = try Activity.request(attributes: attributes, content: content(o.start), pushType: nil)
                }
            } catch {
                print("Swim Live Activity not requested: \(error)")
            }
        }
    }

    // MARK: - Background refresh

    /// So weekly swims keep getting scheduled when the app isn't opened.
    nonisolated static let refreshTask = "com.bensheldon.aquaticpark.swims"

    /// Asks iOS for a background refresh in about an hour, while there are swims, so a started
    /// swim's Live Activity gets the latest conditions. iOS decides when it really runs.
    nonisolated static func scheduleRefresh() {
        guard !SwimSessions.load().isEmpty else { return }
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
