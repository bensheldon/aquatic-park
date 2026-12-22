import ActivityKit
import SwiftUI
import WidgetKit

/// A swim's Live Activity: the swim's time and the conditions predicted for its start. No
/// countdown. After the swim starts, it shows the latest conditions the app has sent, with their
/// time.
struct ScheduleLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SwimActivityAttributes.self) { context in
            ScheduleLockScreenView(attributes: context.attributes, state: context.state)
                .activityBackgroundTint(Color.black.opacity(0.75))
                .activitySystemActionForegroundColor(Palette.primary)
                .widgetURL(URL(string: "aquaticpark://schedule"))
        } dynamicIsland: { context in
            let a = context.attributes, c = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ScheduleArrow(state: c, size: 34).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(a.timeText).font(.title3.weight(.semibold)).foregroundStyle(Palette.primary)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text((a.label.isEmpty ? "Schedule" : a.label) + " · " + a.conditionsLabel(c))
                        .font(.subheadline).foregroundStyle(Palette.secondary).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ScheduleConditionsView(state: c, start: a.start).padding(.horizontal, 4)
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

/// The current and its kind, the next slack or peak, then the water and wind.
struct ScheduleConditionsView: View {
    let state: ScheduleConditions
    var start: Date? = nil
    var body: some View {
        if let speed = state.speedText {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    // Colored by the current, as on the Current tab.
                    Text(speed).font(.title3.weight(.semibold)).foregroundStyle(state.color)
                    Text(state.kind ?? "").font(.subheadline.weight(.medium)).foregroundStyle(state.direction == 0 ? Palette.primary : state.color)
                    Spacer(minLength: 0)
                    if let next = state.next { Text(next).font(.subheadline).foregroundStyle(Palette.secondary) }
                }
                HStack(spacing: 12) {
                    if let w = state.waterTempF {
                        Label(Temperature.degrees(w, fahrenheit: state.fahrenheit), systemImage: "water.waves")
                    }
                    if let wind = state.windText { Label(wind, systemImage: "wind") }
                }
                .labelStyle(SmallLabelStyle())
                .font(.subheadline.weight(.medium))
            }
            .lineLimit(1).minimumScaleFactor(0.8)
        } else {
            Text("Conditions come closer to the time").font(.subheadline).foregroundStyle(Palette.secondary)
        }
    }
}

struct ScheduleLockScreenView: View {
    let attributes: SwimActivityAttributes
    let state: ScheduleConditions
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                ScheduleArrow(state: state, size: 36)
                VStack(alignment: .leading, spacing: 0) {
                    Text(attributes.label.isEmpty ? "Schedule" : attributes.label).font(.headline).foregroundStyle(Palette.primary)
                    // Which conditions these are: "For 4:00 pm", or "As of 2:05 pm".
                    Text(attributes.conditionsLabel(state)).font(.subheadline).foregroundStyle(Palette.secondary)
                }
                Spacer(minLength: 4)
                Text(attributes.timeText).font(.title2.weight(.semibold)).foregroundStyle(Palette.primary)
            }
            ScheduleConditionsView(state: state, start: attributes.start)
        }
        .padding(16)
    }
}

extension SwimActivityAttributes {
    /// "For 4:00 pm", or "As of 2:05 pm".
    func conditionsLabel(_ c: ScheduleConditions) -> String {
        SchedulePlanner.conditionsLabel(start: start, time: c.time, current: current ?? false)
    }
}
