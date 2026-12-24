import SwiftUI
import WidgetKit

@main
struct AquaticParkWatchWidgets: WidgetBundle {
    var body: some Widget {
        TideCurrentComplication()
        SmallComplication()
    }
}

struct MomentEntry: TimelineEntry {
    var moment: WatchMoment
    var style: WideStyle
    var small = SmallStyle.chosen
    var date: Date { moment.time }
}

/// One request for both complications: they ask for their timelines at about the same time.
actor FeedLoader {
    static let shared = FeedLoader()
    private var loading: Task<ParsedFeeds, Never>?

    func load() async -> ParsedFeeds {
        // The watch app or the other complication just got it.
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
        let feeds = LatestFeed.saved(), style = WideStyle.chosen
        completion(feeds.current == nil ? sample : MomentEntry(moment: WatchMoment(at: .now, feeds: feeds, style: style), style: style))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MomentEntry>) -> Void) {
        Task {
            let feeds = await FeedLoader.shared.load(), now = Date.now, style = WideStyle.chosen
            // As on the iPhone: an hour, or a minute when there's no data at all.
            completion(Timeline(entries: WatchMoment.timeline(from: now, feeds: feeds, style: style).map { MomentEntry(moment: $0, style: style) },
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
        let style = WideStyle.chosen
        return MomentEntry(moment: WatchMoment(at: now, feeds: f, style: style), style: style)
    }
}

struct TideCurrentComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TideCurrent", provider: MomentProvider()) { entry in
            WideView(moment: entry.moment, style: entry.style).containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Tide and current")
        .description("The tide and the current, now and next.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct SmallComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TideCurrentSmall", provider: MomentProvider()) { entry in
            SmallView(moment: entry.moment, style: entry.small).containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Tide and current, small")
        .description("The tide and the current now.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}
