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
                    Text([a.label.isEmpty ? "Schedule" : a.label, h.subtitle].compactMap { $0 }.joined(separator: " · "))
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

struct ScheduleArrow: View {
    let state: ScheduleConditions
    let size: CGFloat
    var body: some View {
        Image(uiImage: WavyArrow.image(direction: state.direction, color: UIColor(state.color), size: size, tilt: state.tilt, length: state.length))
            .accessibilityHidden(true)
    }
}

/// The current and its kind, the next slack or peak, then any beach warning, the water and wind.
struct ScheduleConditionsView: View {
    let state: ScheduleConditions
    /// The conditions are for a start still ahead, so the water temperature is a forecast.
    var ahead = false
    private func waterAndWind(wind: String?) -> some View {
        HStack(spacing: 12) {
            if let warning = state.warning { WarningLabel(warning: warning, beach: state.beach(now: .now)) }
            if let water = state.waterText(ahead: ahead) { Label(water, systemImage: "water.waves") }
            if let wind { Label(wind, systemImage: "wind") }
        }
    }

    var body: some View {
        if let speed = state.speedText {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    // Colored by the current, as on the Current tab.
                    Text(speed).font(.title3.weight(.semibold)).foregroundStyle(state.color)
                    Text(state.kindAfterSpeed ?? "").font(.subheadline.weight(.medium)).foregroundStyle(state.direction == 0 ? Palette.primary : state.color)
                    Spacer(minLength: 0)
                    if let next = state.next { Text(next).font(.subheadline).foregroundStyle(Palette.secondary) }
                }
                // Where it doesn't all fit, the wind's compass point gives way; its arrow stays.
                ViewThatFits(in: .horizontal) {
                    waterAndWind(wind: state.windText)
                    waterAndWind(wind: state.shortWindText)
                }
                .labelStyle(SmallLabelStyle())
                .font(.subheadline.weight(.medium))
            }
            .lineLimit(1).minimumScaleFactor(0.8)
        } else {
            HStack(spacing: 12) {
                if let warning = state.warning { WarningLabel(warning: warning, beach: state.beach(now: .now)).font(.subheadline.weight(.medium)) }
                Text("Conditions come closer to the time").font(.subheadline).foregroundStyle(Palette.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

/// "Unsafe · today" after the water quality's icon, or "Closed · today" after a warning triangle.
/// The word makes it read as a warning without color.
struct WarningLabel: View {
    let warning: BeachWarning
    let beach: BeachStatus
    var body: some View {
        HStack(spacing: 3) {
            WarningIcon(warning: warning, color: warning.color)
            Text(beach.shortText() ?? warning.short).foregroundStyle(Palette.primary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(beach.sentence ?? warning.sentence)
    }
}

struct ScheduleLockScreenView: View {
    let attributes: SwimActivityAttributes
    let state: ScheduleConditions
    var stale = false
    var body: some View {
        let h = attributes.header(state, stale: stale)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                ScheduleArrow(state: state, size: 36)
                VStack(alignment: .leading, spacing: 0) {
                    // A long name wraps to a second line rather than being cut off.
                    Text(attributes.label.isEmpty ? "Schedule" : attributes.label).font(.headline).foregroundStyle(Palette.primary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    // "Starts 11:00 pm" when the time on the right is the conditions' time.
                    if let sub = h.subtitle {
                        Text(sub).font(.subheadline).foregroundStyle(Palette.secondary)
                    }
                }
                Spacer(minLength: 4)
                HeaderTime(header: h, font: .title2.weight(.semibold)).fixedSize()
            }
            ScheduleConditionsView(state: state, ahead: h.ahead)
        }
        .padding(16)
    }
}

extension SwimActivityAttributes {
    func header(_ c: ScheduleConditions, stale: Bool) -> SchedulePlanner.Header {
        SchedulePlanner.header(start: start, startText: timeText, time: c.time, current: current ?? false, stale: stale)
    }
}

/// The time on the right, with "Scheduled", "Now" or "As of" above it.
struct HeaderTime: View {
    let header: SchedulePlanner.Header
    let font: Font
    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            if let caption = header.caption { Text(caption).font(.caption).foregroundStyle(Palette.secondary) }
            Text(header.time).font(font).foregroundStyle(Palette.primary)
        }
    }
}
