import SwiftUI
import WidgetKit

/// The wide complication: the current now, the next slack and max, and the current along the
/// tide's curve. The tide has no words, because its height doesn't matter for swimming.
struct WideView: View {
    let moment: WatchMoment
    /// °F or °C follows the watch's own region.
    var fahrenheit = Temperature.systemFahrenheit
    @Environment(\.widgetRenderingMode) private var renderingMode
    private var g: Glance { moment.glance }
    private var full: Bool { renderingMode == .fullColor }
    private var plain: Color { full ? Palette.primary : .white }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if g.current == nil {
                Text("Aquatic Park").font(.headline).widgetAccentable()
                Text("No data. Open the app.").font(.footnote).foregroundStyle(.secondary)
            } else {
                // Each line is the first of these that fits, so nothing is cut off.
                ViewThatFits(in: .horizontal) {
                    // The water temperature always shows.
                    now(18); now(17); now(16); now(15); now(14); now(13); now(smallestText)
                    now(smallestText, tracking: -0.4)
                }
                // Into the empty space above and below the lines' letters.
                TideCurrentChart(window: moment.chart).padding(.top, -1).padding(.bottom, -3)
                ViewThatFits(in: .horizontal) {
                    next(14); next(13); next(smallestText)
                    next(14, direction: false); next(13, direction: false); next(smallestText, direction: false)
                    next(14, speed: false); next(13, speed: false); next(smallestText, speed: false)
                    next(14, direction: false, speed: false); next(13, direction: false, speed: false); next(smallestText, direction: false, speed: false)
                    next(smallestText, direction: false, speed: false, half: false)
                }
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(moment.spoken)
    }

    /// "2.0 kt building ebb   59°"
    private func now(_ size: CGFloat, tracking: CGFloat = 0) -> some View {
        HStack(spacing: 0) {
            Text(g.nowText).tracking(tracking).foregroundStyle(full ? g.currentColor : .white).widgetAccentable()
            if let w = g.waterTempF {
                Spacer(minLength: 7)
                Text("\(Int(Temperature.value(w, fahrenheit: fahrenheit).rounded()))°").foregroundStyle(plain)
            }
        }
        .font(boldFont(size))
    }

    /// "Max ebb 2.7 kt 2:49p   Slack 7:30p". `half` is the "a" or "p".
    private func next(_ size: CGFloat, direction: Bool = true, speed: Bool = true, half: Bool = true) -> some View {
        HStack(spacing: 3) {
            ForEach(Array(moment.upcoming.enumerated()), id: \.offset) { i, e in
                if i > 0 { Spacer(minLength: 7) }
                Group {
                    Text(e.type == "slack" ? "Slack" : ["Max", direction ? e.type : nil, speed ? "\(knots(e.v)) kt" : nil].compactMap { $0 }.joined(separator: " "))
                    Text(half ? Parsers.clock(e.t) : shortClock(e.t))
                }
                // The whole event is one color, and a tinted face tints it together.
                .foregroundStyle(full ? e.color : .white).accentable(e.type != "slack")
            }
        }
        .font(boldFont(size))
    }
}
