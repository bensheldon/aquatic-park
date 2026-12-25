import SwiftUI
import WidgetKit

#if !UI_BOARD // The UI board draws these views in its own app.
@main
#endif
struct AquaticParkWatchWidgets: WidgetBundle {
    var body: some Widget {
        TideCurrentComplication()
        SmallComplication()
        WaterAirComplication()
    }
}

struct MomentEntry: TimelineEntry {
    var moment: WatchMoment
    var date: Date { moment.time }
}

/// One request for all the complications: they ask for their timelines at about the same time.
actor FeedLoader {
    static let shared = FeedLoader()
    private var loading: Task<ParsedFeeds, Never>?

    func load() async -> ParsedFeeds {
        // The watch app or another complication just got it.
        if let key = API.latestURL?.absoluteString, let at = ResponseCache.savedAt(key), Date.now.timeIntervalSince(at) < 300 {
            let saved = LatestFeed.saved()
            if saved.current != nil { return saved }
        }
        if let loading { return await loading.value }
        let task = Task { await LatestFeed.load(session: .shared) }
        loading = task
        defer { loading = nil }
        return await task.value
    }
}

struct MomentProvider: TimelineProvider {
    func placeholder(in context: Context) -> MomentEntry { sample }

    func getSnapshot(in context: Context, completion: @escaping (MomentEntry) -> Void) {
        let feeds = LatestFeed.saved()
        completion(feeds.current == nil ? sample : MomentEntry(moment: WatchMoment(at: .now, feeds: feeds)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MomentEntry>) -> Void) {
        Task {
            let feeds = await FeedLoader.shared.load(), now = Date.now
            // As on the iPhone: an hour, or a minute when there's no data at all.
            completion(Timeline(entries: WatchMoment.timeline(from: now, feeds: feeds).map { MomentEntry(moment: $0) },
                                policy: .after(now + (feeds.current == nil ? 60 : 3600))))
        }
    }

    /// Shown in the list of complications before there's any data.
    private var sample: MomentEntry {
        let now = Date.now
        func at(_ h: Double) -> Date { now + h * 3600 }
        var f = ParsedFeeds()
        f.tideHiLo = [Event(t: at(-10), type: "L", v: 0.5), Event(t: at(-3.5), type: "H", v: 5.9), Event(t: at(3), type: "L", v: 0.2),
                      Event(t: at(9), type: "H", v: 4.8), Event(t: at(14), type: "L", v: 2.6), Event(t: at(20), type: "H", v: 5.8)]
        f.tide = Parsers.curveFromHiLo(f.tideHiLo!)
        f.current = stride(from: -8.0, through: 20, by: 0.5).map { Point(t: at($0), v: -2.1 * sin(.pi * ($0 + 2) / 6)) }
        f.currentEvents = [-8.0, -5, -2, 1, 4, 7, 10, 13, 16, 19].enumerated().map { i, h in
            i % 2 == 0 ? Event(t: at(h), type: "slack", v: 0) : Event(t: at(h), type: i % 4 == 1 ? "flood" : "ebb", v: i % 4 == 1 ? 2.1 : -2.1)
        }
        f.citySamples = [CitySample(value: "10", date: DayFeed.date(of: now), over: false)]; f.citySample = f.citySamples?.first
        f.airQuality = [Point(t: at(-1), v: 38), Point(t: at(20), v: 38)]
        return MomentEntry(moment: WatchMoment(at: now, feeds: f))
    }
}

struct TideCurrentComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TideCurrent", provider: MomentProvider()) { entry in
            WideView(moment: entry.moment).containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Tide and current")
        .description("The tide and the current, now and next.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct SmallComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TideCurrentSmall", provider: MomentProvider()) { entry in
            RoundView(moment: entry.moment).containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Current")
        .description("The current now, and the next slack or max.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct WaterAirComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WaterAir", provider: MomentProvider()) { entry in
            WaterAirView(glance: entry.moment.glance).containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Water and air quality")
        .description("The city's latest water sample or beach warning, and the AQI.")
        .supportedFamilies([.accessoryCircular])
    }
}
