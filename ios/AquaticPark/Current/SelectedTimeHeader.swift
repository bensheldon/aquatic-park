import SwiftUI

/// The selected date and time, with the current then beside it.
struct SelectedTimeHeader: View {
    let store: DashboardStore
    let time: Date
    let now: Date
    let showsCurrent: Bool

    var body: some View {
        let v = Parsers.interp(store.current, at: time)
        let slack = abs(v) < 0.05
        let color = slack ? Color.white : v >= 0 ? Palette.flood : Palette.ebb
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(Self.dayFormatter.string(from: time))
                Spacer()
                if showsCurrent { SectionLabel("Current · Alcatraz SW") }
            }
            .font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.secondary)
            // The time's top level with the top of the current's speed.
            HStack(alignment: .top, spacing: 0) {
                Text(Self.timeFormatter.string(from: time)).font(.system(size: 34, weight: .bold)).monospacedDigit()
                    // Never a second line, which would move the chart: "12:10 AM" beside "building flood" just
                    // fits on a small iPhone.
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundStyle(Scrub.isTraveling(time, now: now) ? Palette.travel : Palette.primary)
                    .accessibilityIdentifier("selectedTime")
                Spacer(minLength: 4)
                // The water and weather tab leaves the current to the Current tab.
                if showsCurrent {
                    // The tab bar's arrow, tilted for where the current is in its cycle at the selected time.
                    // Any current at all shows its direction, even at slack. Only 0.0 kt has no head.
                    let dir = abs(v) < 0.05 ? 0 : (v >= 0 ? 1 : -1)
                    let tilt = dir == 0 ? 0 : CurrentTilt.degrees(at: time, events: store.currentEvents)
                    // The speed over "building flood", "max ebb" or "dying ebb", together no taller than the time.
                    let kind = CurrentTilt.kindAfterSpeed(v, at: time, events: store.currentEvents)
                    // The arrow centered beside the two lines.
                    HStack(alignment: .center, spacing: 12) {
                        Image(uiImage: TabPreview.cachedArrow(direction: dir, color: color, size: 34, tilt: tilt,
                                                               length: CurrentTilt.length(speed: v, at: time, events: store.currentEvents)))
                            .accessibilityHidden(true)
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(String(format: "%.1f kt", abs(v))).font(.system(size: 22, weight: .bold)).monospacedDigit()
                            Text(kind).font(.system(size: 13, weight: .medium))
                        }
                        .foregroundStyle(color)
                    }
                }
            }
        }
        .padding(.top, 4)
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US"); f.dateFormat = "EEEE, MMM d"; return f
    }()
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US"); f.dateFormat = "h:mm a"; return f
    }()
}
