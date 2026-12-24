import SwiftUI
import WidgetKit

/// The wide complication: the tide and the current now, and over the hours around now.
struct WideView: View {
    let moment: WatchMoment
    let style: WideStyle
    /// °F or °C follows the watch's own region.
    var fahrenheit = Temperature.systemFahrenheit
    @Environment(\.widgetRenderingMode) private var renderingMode
    private var g: Glance { moment.glance }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if g.current == nil && g.tide == nil {
                Text("Aquatic Park").font(.headline).widgetAccentable()
                Text("No data. Open the app to update.").font(.footnote).foregroundStyle(.secondary)
            } else if style == .text {
                Fitted { tideLine($0) }
                Fitted { currentLine($0) }
                TideCurrentChart(window: moment.chart, style: style)
            } else {
                Fitted { header($0) }
                TideCurrentChart(window: moment.chart, style: style)
                if style == .bars { Fitted(max: 13) { next($0) } }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([g.tideText.map { "Tide \($0)" }, g.nextTideText, g.accessibilitySummary].compactMap { $0 }.joined(separator: ", "))
    }

    /// "5.7 ft ↓": the tide now, and whether it's rising.
    @ViewBuilder private func tideNow(_ fit: Fit) -> some View {
        if let tide = g.tide {
            Text(feet(tide) + (fit.units ? " ft" : "") + (g.tideRising.map { $0 ? " ↑" : " ↓" } ?? ""))
        }
    }

    /// "2.4 kt Max ebb", or "Slack". The words give the direction on a tinted face.
    @ViewBuilder private func currentNow(_ fit: Fit) -> some View {
        if let speed = g.current {
            if g.direction != 0 { Text(String(format: "%.1f", abs(speed)) + (fit.units ? " kt" : "")) }
            Text((fit.phase ? g.kind : g.directionWord?.capitalized) ?? "")
                .foregroundStyle(renderingMode == .fullColor ? g.currentColor : .white).widgetAccentable()
        }
    }

    /// "Slack 3:40p" or "Max 2:49p". The current now already says which way it's building.
    @ViewBuilder private func nextCurrent(_ fit: Fit) -> some View {
        if let n = g.next { event(n.type == "slack" ? "Slack" : g.direction == 0 ? Glance.name(n) : "Max", n.t, fit) }
    }

    /// "5.7 ft ↓   2.4 kt Max ebb"
    private func header(_ fit: Fit) -> some View {
        HStack(spacing: 3) { tideNow(fit); Spacer(minLength: 5); currentNow(fit) }.font(boldFont(fit.size))
    }

    /// "Low 5:04p  Slack 3:40p  58°"
    private func next(_ fit: Fit) -> some View {
        HStack(spacing: 3) {
            if let t = g.nextTide { event(t.type == "H" ? "High" : "Low", t.t, fit) }
            Spacer(minLength: 4)
            nextCurrent(fit)
            if fit.units, let w = g.waterTempF {
                Spacer(minLength: 4)
                Text("\(Int(Temperature.value(w, fahrenheit: fahrenheit).rounded()))°")
            }
        }
        .font(boldFont(fit.size))
    }

    @ViewBuilder private func event(_ name: String, _ t: Date, _ fit: Fit) -> some View {
        Text(name).widgetAccentable()
        // Without "a" or "p" when there's no room: it's always the next one.
        Text(fit.phase || style == .text ? Parsers.clock(t) : String(Parsers.clock(t).dropLast()))
    }

    /// "5.7 ft ↓   Low −1.7 5:04p"
    private func tideLine(_ fit: Fit) -> some View {
        HStack(spacing: 3) {
            tideNow(fit)
            Spacer(minLength: 5)
            if let t = g.nextTide {
                Text(t.type == "H" ? "High" : "Low").widgetAccentable()
                Text((fit.phase ? feet(t.v) + " " : "") + Parsers.clock(t.t))
            }
        }
        .font(boldFont(fit.size))
    }

    /// "2.4 kt Max ebb   Slack 3:40p"
    private func currentLine(_ fit: Fit) -> some View {
        HStack(spacing: fit.units ? 3 : 2) { currentNow(fit); Spacer(minLength: fit.units ? 5 : 3); nextCurrent(fit) }.font(boldFont(fit.size))
    }
}

private func boldFont(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold) }

/// "5.7" or "−1.7", with a real minus sign.
private func feet(_ v: Double) -> String {
    let s = String(format: "%.1f", v)
    return s == "-0.0" ? "0.0" : s.replacingOccurrences(of: "-", with: "−")
}

/// How much of a line to show.
struct Fit {
    var size: CGFloat
    /// With "ft" and "kt", and the water temperature.
    var units = true
    /// With "Building", "Max" or "Dying", and the height of the next tide.
    var phase = true
}

/// A line at the largest size that fits, so nothing is cut off. When even `smallestText` is too
/// wide (the smallest watches), it leaves out the units, then the phase.
struct Fitted<Line: View>: View {
    var max: CGFloat = 15
    @ViewBuilder var line: (Fit) -> Line

    var body: some View {
        ViewThatFits(in: .horizontal) {
            line(Fit(size: max)); line(Fit(size: max - 1)); line(Fit(size: smallestText))
            line(Fit(size: smallestText, units: false)); line(Fit(size: smallestText, units: false, phase: false))
        }
        .lineLimit(1)
    }
}

/// The small complications: the tide and the current now.
struct SmallView: View {
    let moment: WatchMoment
    let style: SmallStyle
    @Environment(\.widgetFamily) private var family
    private var g: Glance { moment.glance }

    var body: some View {
        switch family {
        case .accessoryInline: Text(g.inlineText)
        case .accessoryCorner:
            CurrentArrow(glance: g, size: 30).widgetLabel(g.inlineText).accessibilityLabel(g.accessibilitySummary)
        default: RoundView(moment: moment, style: style)
        }
    }
}

/// The round one. An up or down arrow is always the tide; a left or right arrow is always the
/// current (ebb left, flood right).
struct RoundView: View {
    let moment: WatchMoment
    let style: SmallStyle
    @Environment(\.widgetRenderingMode) private var renderingMode
    private var g: Glance { moment.glance }
    private var full: Bool { renderingMode == .fullColor }

    private var tide: String { g.tide.map { feet($0) + (g.tideRising.map { $0 ? "↑" : "↓" } ?? "") } ?? "–" }
    private var speed: String { g.current.map { String(format: "%.1f", abs($0)) } ?? "–" }
    private var arrow: String { g.direction == 0 ? "" : g.direction > 0 ? "→" : "←" }
    private var word: String { g.directionWord ?? "" }
    private var tideColor: Color { full ? Palette.tideLabel : .white }
    private var currentColor: Color { full ? g.currentColor : .white }

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            // Three lines don't fit in the circle on watches under 45 mm (42 to 47 points).
            let compact = d < 49
            ZStack {
                switch style {
                case .stack: AccessoryWidgetBackground().clipShape(Circle()); stack(compact)
                case .gauge: gauge(d, compact)
                case .curve: AccessoryWidgetBackground().clipShape(Circle()); curve(d, compact)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([g.tideText.map { "Tide \($0)" }, g.accessibilitySummary].compactMap { $0 }.joined(separator: ", "))
    }

    private func stack(_ compact: Bool) -> some View {
        VStack(spacing: -3) {
            Text(tide).font(boldFont(compact ? 14 : 15)).foregroundStyle(tideColor)
            // The arrow stands in for the word when there's no room for it.
            Text(compact ? speed + arrow : speed).font(boldFont(compact ? 14 : 17)).foregroundStyle(currentColor).widgetAccentable()
            if !compact { Text(word).font(boldFont(smallestText)).foregroundStyle(currentColor).widgetAccentable() }
        }
    }

    private func gauge(_ d: CGFloat, _ compact: Bool) -> some View {
        ZStack {
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2), r = d / 2 - 1.5
                // 0 is slack, at the top; the ends are the fastest current in the data.
                func angle(_ f: Double) -> Angle { .degrees(-90 + 115 * f) }
                func arc(_ a: Double, _ b: Double) -> Path { Path { $0.addArc(center: c, radius: r, startAngle: angle(a), endAngle: angle(b), clockwise: false) } }
                let style = StrokeStyle(lineWidth: 3, lineCap: .round)
                ctx.stroke(arc(-1, -0.1), with: .color((full ? Palette.ebb : .white).opacity(0.35)), style: style)
                ctx.stroke(arc(0.1, 1), with: .color((full ? Palette.flood : .white).opacity(0.35)), style: style)
                guard let v = g.current else { return }
                let f = min(1, max(-1, v / moment.chart.fastest))
                if f > 0.1 { ctx.stroke(arc(0.1, f), with: .color(full ? Palette.flood : .white), style: style) }
                if f < -0.1 { ctx.stroke(arc(f, -0.1), with: .color(full ? Palette.ebb : .white), style: style) }
            }
            .widgetAccentable()
            VStack(spacing: -3) {
                Text(g.direction == 0 ? speed : speed + arrow).font(boldFont(smallestText)).foregroundStyle(currentColor).widgetAccentable()
                Text(tide).font(boldFont(compact ? 12 : 14)).foregroundStyle(tideColor)
                // The next slack, without "am" or "pm": it's always within hours.
                if !compact {
                    Text(moment.nextSlack.map { String(Parsers.clock($0).dropLast()) } ?? " ").font(boldFont(smallestText)).foregroundStyle(currentColor)
                }
            }
        }
    }

    private func curve(_ d: CGFloat, _ compact: Bool) -> some View {
        VStack(spacing: 0) {
            Text(tide).font(boldFont(compact ? 12 : 14)).foregroundStyle(tideColor)
            Canvas { ctx, size in
                let w = moment.chart
                guard let lo = w.samples.map(\.tide).min(), let hi = w.samples.map(\.tide).max(), hi > lo else { return }
                func p(_ t: Date, _ v: Double) -> CGPoint {
                    CGPoint(x: size.width * CGFloat(t.timeIntervalSince(w.start) / w.end.timeIntervalSince(w.start)),
                            y: size.height - 3 - CGFloat((v - lo) / (hi - lo)) * (size.height - 6))
                }
                ctx.stroke(Path { $0.addLines(w.samples.map { p($0.t, $0.tide) }) }, with: .color(tideColor), lineWidth: 1.5)
                let now = p(w.time, w.tide(at: w.time))
                ctx.fill(Path(ellipseIn: CGRect(x: now.x - 3, y: now.y - 3, width: 6, height: 6)), with: .color(.white))
            }
            .frame(width: d - 8, height: d * (compact ? 0.2 : 0.28))
            .widgetAccentable()
            Text(g.direction == 0 ? word : speed + arrow).font(boldFont(compact ? 12 : 13)).foregroundStyle(currentColor)
        }
    }
}
