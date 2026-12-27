import WidgetKit

struct MomentEntry: TimelineEntry {
    var moment: WatchMoment
    var date: Date { moment.time }
}
