import WidgetKit

/// The widgets' timeline: the API's data at a time every 15 minutes for the next 12 hours. The
/// current and tide are predictions, so the widget stays right between reloads. It asks the API
/// again after an hour, when the API has new data.
struct ConditionsProvider: TimelineProvider {
    static var fahrenheit: Bool { Temperature.fahrenheit(saved: AppGroup.defaults.string(forKey: Temperature.key) ?? "") }

    func placeholder(in context: Context) -> ConditionsEntry {
        ConditionsEntry(date: .now, glance: .sample, fahrenheit: Self.fahrenheit, tide: .sampleTide)
    }

    func getSnapshot(in context: Context, completion: @escaping (ConditionsEntry) -> Void) {
        let feeds = LatestFeed.saved()
        let glance = feeds.current == nil ? Glance.sample : Glance(at: .now, feeds: feeds)
        completion(ConditionsEntry(date: .now, glance: glance, fahrenheit: Self.fahrenheit,
                                   tide: feeds.tide == nil ? .sampleTide : ConditionsEntry.tide(feeds.tide, at: .now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ConditionsEntry>) -> Void) {
        Task {
            let feeds = await LatestFeed.load(session: .shared)
            let now = Date.now, f = Self.fahrenheit
            let entries = Glance.entryDates(from: now, until: feeds.current?.last?.t)
                .map { ConditionsEntry(date: $0, glance: Glance(at: $0, feeds: feeds), fahrenheit: f,
                                      tide: ConditionsEntry.tide(feeds.tide, at: $0)) }
            // A minute after a failed check, as in the app; otherwise an hour.
            let next = now + (feeds.failed.contains("api") && feeds.current == nil ? 60 : 3600)
            completion(Timeline(entries: entries, policy: .after(next)))
        }
    }
}
