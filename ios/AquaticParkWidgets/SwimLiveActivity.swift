import ActivityKit
import SwiftUI
import WidgetKit

/// A swim's Live Activity: the swim's time and the conditions predicted for its start. No
/// countdown. After the swim starts, it shows the latest conditions the app has sent, with their
/// time.
struct SwimLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SwimActivityAttributes.self) { context in
            SwimLockScreenView(attributes: context.attributes, state: context.state)
                .activityBackgroundTint(Color.black.opacity(0.75))
                .activitySystemActionForegroundColor(Palette.primary)
                .widgetURL(URL(string: "aquaticpark://swims"))
        } dynamicIsland: { context in
            let a = context.attributes, c = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    SwimArrow(state: c, size: 34).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(a.timeText).font(.title3.weight(.semibold)).foregroundStyle(Palette.primary)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(a.label.isEmpty ? "Swim" : a.label)
                        .font(.subheadline).foregroundStyle(Palette.secondary).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    SwimConditionsView(state: c, start: a.start).padding(.horizontal, 4)
                }
            } compactLeading: {
                SwimArrow(state: c, size: 20)
            } compactTrailing: {
                Text(c.speedText ?? Glance.clock(a.start)).font(.caption.weight(.semibold)).foregroundStyle(Palette.primary)
            } minimal: {
                SwimArrow(state: c, size: 18)
            }
            .widgetURL(URL(string: "aquaticpark://swims"))
            .keylineTint(c.color)
        }
    }
}

extension SwimConditions {
    var color: Color {
        switch direction { case 1: Palette.flood; case -1: Palette.ebb; default: Palette.primary }
    }
}

struct SwimArrow: View {
    let state: SwimConditions
    let size: CGFloat
    var body: some View {
        Image(uiImage: WavyArrow.image(direction: state.direction, color: UIColor(state.color), size: size, tilt: state.tilt, length: state.length))
            .accessibilityHidden(true)
    }
}

/// The current and its kind, the next slack or peak, then the water and wind.
struct SwimConditionsView: View {
    let state: SwimConditions
    var start: Date? = nil
    /// After the swim starts, the time of the conditions shown, so old ones read as old.
    private var laterTime: Date? { start.flatMap { state.time > $0 ? state.time : nil } }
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
                if let at = laterTime {
                    Text("Conditions at \(Glance.clock(at))").font(.caption).foregroundStyle(Palette.secondary)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.8)
        } else {
            Text("Conditions come closer to the time").font(.subheadline).foregroundStyle(Palette.secondary)
        }
    }
}

struct SwimLockScreenView: View {
    let attributes: SwimActivityAttributes
    let state: SwimConditions
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                SwimArrow(state: state, size: 36)
                VStack(alignment: .leading, spacing: 0) {
                    Text(attributes.label.isEmpty ? "Swim" : attributes.label).font(.headline).foregroundStyle(Palette.primary)
                    Text(attributes.prep ? "Preparation · Aquatic Park" : "Aquatic Park").font(.subheadline).foregroundStyle(Palette.secondary)
                }
                Spacer(minLength: 4)
                Text(attributes.timeText).font(.title2.weight(.semibold)).foregroundStyle(Palette.primary)
            }
            SwimConditionsView(state: state, start: attributes.start)
        }
        .padding(16)
    }
}
