import WidgetKit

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
