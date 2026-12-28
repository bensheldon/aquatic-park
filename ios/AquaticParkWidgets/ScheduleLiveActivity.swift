import ActivityKit
import SwiftUI
import WidgetKit

/// A schedule's Live Activity: the conditions, and on the right the time they're for (see
/// `SchedulePlanner.header`). No countdown.
struct ScheduleLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SwimActivityAttributes.self) { context in
            ScheduleLockScreenView(attributes: context.attributes, state: context.state, stale: context.isStale)
                .activityBackgroundTint(Color.black.opacity(0.75))
                .activitySystemActionForegroundColor(Palette.primary)
                .widgetURL(URL(string: "aquaticpark://schedule"))
        } dynamicIsland: { context in
            let a = context.attributes, c = context.state, h = a.header(c, stale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ScheduleArrow(state: c, size: 34).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    // In the Dynamic Island, "Now" or "Scheduled" only where it fits.
                    ViewThatFits {
                        HeaderTime(header: h, font: .title3.weight(.semibold))
                        Text(h.time).font(.title3.weight(.semibold)).foregroundStyle(Palette.primary)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    Text([a.label.isEmpty ? Schedule.defaultName : a.label, h.subtitle].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(Palette.secondary).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ScheduleConditionsView(state: c, ahead: h.ahead).padding(.horizontal, 4)
                }
            } compactLeading: {
                ScheduleArrow(state: c, size: 20)
            } compactTrailing: {
                Text(c.speedText ?? Glance.clock(a.start)).font(.caption.weight(.semibold)).foregroundStyle(Palette.primary)
            } minimal: {
                ScheduleArrow(state: c, size: 18)
            }
            .widgetURL(URL(string: "aquaticpark://schedule"))
            .keylineTint(c.color)
        }
    }
}

extension ScheduleConditions {
    var color: Color {
        switch direction { case 1: Palette.flood; case -1: Palette.ebb; default: Palette.primary }
    }
}

extension SwimActivityAttributes {
    func header(_ c: ScheduleConditions, stale: Bool) -> SchedulePlanner.Header {
        SchedulePlanner.header(start: start, startText: timeText, time: c.time, current: current ?? false, stale: stale)
    }
}
