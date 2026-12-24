import SwiftUI
import WidgetKit

private func boldFont(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold) }

/// "2.7": a current's speed, without its direction.
private func knots(_ v: Double) -> String { String(format: "%.1f", abs(v)) }

/// "7:30", without "a" or "p".
private func shortClock(_ t: Date) -> String { String(Parsers.clock(t).dropLast()) }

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
                Text("No data. Open the app to update.").font(.footnote).foregroundStyle(.secondary)
            } else {
                // Each line is the first of these that fits, so nothing is cut off.
                ViewThatFits(in: .horizontal) {
                    now(18); now(17); now(16); now(15)
                    now(16, water: false); now(15, water: false); now(14, water: false); now(smallestText, water: false)
                }
                // Into the empty space above and below the lines' letters.
                TideCurrentChart(window: moment.chart).padding(.top, -1).padding(.bottom, -3)
                ViewThatFits(in: .horizontal) {
                    next(14); next(13); next(smallestText)
                    next(13, direction: false); next(smallestText, direction: false)
                    next(14, speed: false); next(13, speed: false); next(smallestText, speed: false)
                    next(13, direction: false, speed: false); next(smallestText, direction: false, speed: false)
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
    private func now(_ size: CGFloat, water: Bool = true) -> some View {
        HStack(spacing: 4) {
            Text(g.nowText).foregroundStyle(full ? g.currentColor : .white).widgetAccentable()
            if water, let w = g.waterTempF {
                Spacer(minLength: 6)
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
                .foregroundStyle(full ? e.color : .white).widgetAccentable(e.type != "slack")
            }
        }
        .font(boldFont(size))
    }
}

/// The small complications: the current now.
struct SmallView: View {
    let moment: WatchMoment
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    private var g: Glance { moment.glance }

    var body: some View {
        switch family {
        case .accessoryInline: Text(g.inlineText)
        case .accessoryCorner:
            CurrentArrow(glance: g, size: 30).widgetLabel { label }.accessibilityLabel(g.accessibilitySummary)
        default: RoundView(moment: moment)
        }
    }

    /// "2.0 kt ebb · max ebb 2:49 pm", with each part in its color where the face allows it.
    private var label: Text {
        let full = renderingMode == .fullColor, parts = g.inlineParts
        return parts.indices.reduce(Text("")) { all, i in
            all + Text(i == 0 ? "" : " · ") + Text(parts[i].text).foregroundColor(full ? parts[i].color : .white)
        }
    }
}

/// The round one: the speed in a ring that ebb fills to the left and flood to the right, over
/// what's next. "Max" means the current is building, and "Slack" means it's dying.
struct RoundView: View {
    let moment: WatchMoment
    @Environment(\.widgetRenderingMode) private var renderingMode
    private var g: Glance { moment.glance }
    private var full: Bool { renderingMode == .fullColor }
    private var color: Color { full ? g.currentColor : .white }

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            // The time doesn't fit in the circle on watches under 45 mm (42 to 47 points).
            let compact = d < 49
            // Each line is placed by its middle, down from the circle's middle.
            ZStack {
                Canvas { ctx, size in ring(ctx, size, d, compact) }.widgetAccentable()
                speed(compact ? smallestText : 15).foregroundStyle(color).widgetAccentable().offset(y: compact ? -3 : -8)
                if let next = moment.upcoming.first {
                    Group {
                        Text(next.type == "slack" ? "Slack" : "Max").offset(y: compact ? 10 : 5)
                        if !compact { Text(shortClock(next.t)).offset(y: 17) }
                    }
                    .font(boldFont(smallestText)).foregroundStyle(full ? next.color : .white).widgetAccentable(next.type != "slack")
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(moment.spoken)
    }

    /// "2.0kt". "kt" says it's the current.
    private func speed(_ size: CGFloat) -> Text {
        guard let v = g.current else { return Text("–").font(boldFont(size)) }
        return Text(knots(v)).font(boldFont(size)) + Text("kt").font(boldFont(smallestText))
    }

    private func ring(_ ctx: GraphicsContext, _ size: CGSize, _ d: CGFloat, _ compact: Bool) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let line = StrokeStyle(lineWidth: compact ? 3 : 3.6, lineCap: .round), radius = (d - line.lineWidth) / 2 - 0.2
        let end = compact ? 108.0 : 118.0, start = 0.12
        // From the top, 0, to the fastest current in the chart, 1. Ebb goes left and flood goes right.
        func arc(_ to: Double, flood: Bool) -> Path {
            let a = Angle.degrees(-90 + (flood ? end : -end) * start), b = Angle.degrees(-90 + (flood ? end : -end) * to)
            return Path { $0.addArc(center: center, radius: radius, startAngle: a, endAngle: b, clockwise: !flood) }
        }
        ctx.stroke(arc(1, flood: false), with: .color((full ? Palette.ebb : .white).opacity(0.3)), style: line)
        ctx.stroke(arc(1, flood: true), with: .color((full ? Palette.flood : .white).opacity(0.3)), style: line)
        guard let v = g.current, g.direction != 0 else { return }
        // Never shorter than this, so a weak current still shows its side.
        ctx.stroke(arc(max(0.24, min(1, abs(v) / moment.chart.fastest)), flood: v > 0), with: .color(color), style: line)
    }
}
