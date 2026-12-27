import SwiftUI

/// Everything the watch's complications show at one time.
struct WatchMoment: Equatable {
    var time: Date
    var glance: Glance
    var chart: TideCurrentWindow
    /// The next slack and the next max, in the order they come.
    var upcoming: [Event] = []

    init(at time: Date, feeds: ParsedFeeds) {
        self.time = time
        glance = Glance(at: time, feeds: feeds)
        chart = TideCurrentWindow(at: time, feeds: feeds)
        upcoming = Self.upcoming(after: time, kind: glance.kind, events: feeds.currentEvents ?? [])
    }

    /// The next slack and the next max after `time`. While it's slack or max now, that one is
    /// already shown, so it's the one after it.
    static func upcoming(after time: Date, kind: String?, events: [Event]) -> [Event] {
        let later = events.filter { $0.t > time }.sorted { $0.t < $1.t }
        var slack = later.first { $0.type == "slack" }, max = later.first { $0.type != "slack" }
        if kind == "Slack", let m = max { slack = later.first { $0.type == "slack" && $0.t > m.t } }
        else if kind?.hasPrefix("Max") == true, let s = slack { max = later.first { $0.type != "slack" && $0.t > s.t } }
        return [slack, max].compactMap { $0 }.sorted { $0.t < $1.t }
    }

    /// What VoiceOver says for the wide complication: "Building ebb at 2.0 kt, Max ebb 2.7 kt at 2:49 pm, Slack at 7:30 pm".
    var spoken: String {
        guard let speed = glance.speedText else { return "No current data" }
        return ([glance.direction == 0 ? "Slack" : "\(glance.kind ?? "") at \(speed)"] + upcoming.map { "\(Self.name($0)) at \(Glance.clock($0.t))" }).joined(separator: ", ")
    }

    /// "Max ebb 2.7 kt" or "Slack".
    static func name(_ e: Event) -> String { Glance.name(e) + (e.type == "slack" ? "" : String(format: " %.1f kt", abs(e.v))) }

    /// The complications' timeline: the widgets' times, then one last moment with no data. A
    /// complication keeps showing its last entry until it's reloaded, and an old current could
    /// point the wrong way, so after that it says it has no data.
    static func timeline(from now: Date, feeds: ParsedFeeds) -> [WatchMoment] {
        guard feeds.current != nil else { return [WatchMoment(at: now, feeds: feeds)] }
        let dates = Glance.entryDates(from: now, until: feeds.current?.last?.t)
        return dates.map { WatchMoment(at: $0, feeds: feeds) }
            + [WatchMoment(at: dates.last! + 15 * 60, feeds: ParsedFeeds())]
    }
}
