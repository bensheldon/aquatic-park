import SwiftUI
import WidgetKit

/// The small complication: the speed in a ring that ebb fills to the left and flood to the right, over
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
                    .font(boldFont(smallestText)).foregroundStyle(full ? next.color : .white).accentable(next.type != "slack")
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
