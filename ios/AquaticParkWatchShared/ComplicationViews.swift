import SwiftUI
import WidgetKit

private func boldFont(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold) }

private extension View {
    /// `widgetAccentable`, but only without an argument, which the UI board can stand in for.
    @ViewBuilder func accentable(_ on: Bool) -> some View { if on { widgetAccentable() } else { self } }
}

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

/// The water quality over the air quality, for the small slot. A bad result fills its half.
/// The water's half is a little taller, for the sample's age under its number.
struct WaterAirView: View {
    let glance: Glance
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.isLuminanceReduced) private var dimmed
    private var full: Bool { renderingMode == .fullColor }

    /// The only text under 12 points, with a warning's word where the circle is too narrow: at 7 its letters run together, and 9 nearly touches the edge at 40 mm.
    private static let ageSize: CGFloat = 8
    private static let iconWidth: CGFloat = 9.5, iconGap: CGFloat = 1.5
    /// A digit's height, as a share of its font's size.
    private static let cap: CGFloat = 0.705

    var body: some View {
        let halves = WaterAir(glance)
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height), split: CGFloat = 1.5, share = Self.share(halves.water, d), waterHeight = d * share - split / 2
            VStack(spacing: split) {
                half(halves.water, d, .top) { water(halves.water, d, waterHeight) }.frame(height: waterHeight).clipped()
                half(halves.air, d, .bottom) { air(halves.air, d, share) }.frame(height: d - split - waterHeight).clipped()
            }
            .frame(width: d, height: d).clipShape(Circle())
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WaterAir.spoken(glance))
    }

    @ViewBuilder private func half(_ h: WaterAir.Half, _ d: CGFloat, _ edge: Alignment, @ViewBuilder _ content: () -> some View) -> some View {
        if h.bad {
            // The value is cut out of the fill, because a tinted face would draw both in one color.
            ZStack {
                Rectangle().fill(full ? h.color : .white).opacity(dimmed ? 0.8 : 1)
                content().blendMode(.destinationOut)
            }
            .compositingGroup().widgetAccentable()
        } else {
            ZStack {
                // Faces draw this as a circle, so each half shows its part of a whole one.
                Color.clear.overlay(alignment: edge) { AccessoryWidgetBackground().frame(width: d, height: d) }
                content().foregroundStyle(full ? h.color : .white).widgetAccentable()
            }
        }
    }

    /// The number, with the sample's age right under it, both placed up from the bottom of the half.
    @ViewBuilder private func water(_ h: WaterAir.Half, _ d: CGFloat, _ height: CGFloat) -> some View {
        let compact = d < 49
        if h.warning {
            let ageHeight = h.age == nil ? 0 : Self.ageSize * Self.cap, bottom: CGFloat = h.age == nil ? (compact ? 3.3 : 5.3) : compact ? 1.6 : 2.6
            let baseline = height - bottom - ageHeight - (h.age == nil ? 0 : compact ? 1.4 : 2.2)
            let text = h.text ?? "", size = Self.warningSize(text) { Self.chord(baseline - $0 + 0.8, d) }
            Text(text).font(boldFont(size)).tracking(-0.6).fixedSize().position(x: d / 2, y: baseline - size * Self.cap / 2)
            if let age = h.age {
                Text(age).font(.system(size: Self.ageSize, weight: .bold)).fixedSize().position(x: d / 2, y: height - bottom - ageHeight / 2)
            }
        } else if let age = h.age {
            let text = h.text ?? "–", faint = h.text == nil && !full
            let ageHeight = Self.ageSize * Self.cap, bottom: CGFloat = compact ? 2.1 : 2.6
            let baseline = height - bottom - ageHeight - (compact ? 1.7 : 2.2)
            let fit = Self.fit(text, compact) { Self.chord(baseline - $0 + 0.8, d) - 1.5 }
            value(text, fit, QualitySymbol.water, d, y: baseline - fit.size * Self.cap / 2).opacity(faint ? 0.6 : 1)
            Text(age).font(.system(size: Self.ageSize, weight: .bold)).fixedSize().opacity(faint ? 0.85 : 1)
                .position(x: d / 2, y: height - bottom - ageHeight / 2)
        } else {
            value("–", (compact ? smallestText : 15, true), QualitySymbol.water, d, y: height / 2 + 1).opacity(full ? 1 : 0.6)
        }
    }

    private func air(_ h: WaterAir.Half, _ d: CGFloat, _ share: CGFloat) -> some View {
        let compact = d < 49, top: CGFloat = compact ? 2.4 : 3, start = d * share + 0.75 + top, text = h.text ?? "–"
        let fit = Self.fit(text, compact) { Self.chord(d - start - $0 + 0.8, d) - 1 }
        return value(text, fit, QualitySymbol.air, d, y: top + fit.size * Self.cap / 2).opacity(h.text == nil && !full ? 0.6 : 1)
    }

    private func value(_ text: String, _ fit: (size: CGFloat, icon: Bool), _ symbol: String, _ d: CGFloat, y: CGFloat) -> some View {
        HStack(spacing: Self.iconGap) {
            if fit.icon { QualitySymbol.image(symbol).font(.system(size: 8.5, weight: .bold)).frame(width: Self.iconWidth) }
            Text(text).font(boldFont(fit.size))
        }
        .fixedSize().position(x: d / 2, y: y)
    }

    /// The water's share of the circle. On small watches a warning gets a little more, as its word
    /// needs the circle's width.
    private static func share(_ water: WaterAir.Half, _ d: CGFloat) -> CGFloat { water.warning && d < 49 ? 0.61 : 0.565 }

    /// The biggest size a warning's word fits at, so the circle never cuts it off.
    private static func warningSize(_ text: String, room: (CGFloat) -> CGFloat) -> CGFloat {
        [smallestText, 11, 10].first { size in
            (text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: .semibold)]).width - 0.6 * CGFloat(text.count) <= room(size * cap)
        } ?? 9
    }

    /// How wide the circle is, this far in from its top or bottom.
    private static func chord(_ y: CGFloat, _ d: CGFloat) -> CGFloat { 2 * max(0, y * (d - y)).squareRoot() }

    /// The biggest text that fits with its icon, or else without it. `room` takes the digits' height.
    private static func fit(_ text: String, _ compact: Bool, room: (CGFloat) -> CGFloat) -> (size: CGFloat, icon: Bool) {
        let sizes: [CGFloat] = compact ? [smallestText] : [15, 14, 13, smallestText]
        func fits(_ size: CGFloat, _ extra: CGFloat) -> Bool {
            (text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: .semibold)]).width + extra <= room(size * cap)
        }
        if let size = sizes.first(where: { ($0 > smallestText || compact) && fits($0, iconWidth + iconGap) }) { return (size, true) }
        return (sizes.first { fits($0, 0) } ?? smallestText, false)
    }
}
