import SwiftUI

/// The current and its kind, the next slack or peak, then any beach warning, the water and wind, and any small craft advisory.
struct ScheduleConditionsView: View {
    let state: ScheduleConditions
    /// The conditions are for a start still ahead, so the water temperature is a forecast.
    var ahead = false
    private func waterAndWind(wind: String?, advisory: Font = .subheadline, spacing: CGFloat = 12) -> some View {
        HStack(spacing: spacing) {
            if let warning = state.warning { WarningLabel(warning: warning, beach: state.beach(now: .now)) }
            if let water = state.waterText(ahead: ahead) { Label(water, systemImage: "water.waves") }
            if let wind { Label(wind, systemImage: "wind") }
            if state.showsAdvisory {
                Text(SmallCraftAdvisory.name).foregroundStyle(Palette.amber).font(advisory.weight(.medium)).frame(maxWidth: .infinity, alignment: .trailing)
            }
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
                    if state.showsAdvisory {
                        // Then the advisory is smaller and closer. With large text this line stays at the standard size,
                        // because a second line would make the Live Activity too tall, and iOS cuts off what's over 160 points.
                        waterAndWind(wind: state.shortWindText, advisory: .footnote, spacing: 8)
                            .dynamicTypeSize(...DynamicTypeSize.large)
                    }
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
