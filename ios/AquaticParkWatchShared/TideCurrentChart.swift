import SwiftUI
import WidgetKit

/// The smallest text on the watch: Apple's minimum for watchOS.
let smallestText: CGFloat = 12

/// The tide and the current over time, for the wide complication and the watch app.
///
/// Many watch faces tint everything one color, so color alone can't say which way the current
/// runs. There, flood is solid and ebb is an outline. On every face, an arrow marks each peak:
/// right for flood and left for ebb, as on the iPhone.
struct TideCurrentChart: View {
    let window: TideCurrentWindow
    let style: WideStyle
    /// The watch app is showing another time than now, so the marker is amber, as on the iPhone.
    var traveling = false
    @Environment(\.widgetRenderingMode) private var renderingMode
    /// The always-on display, with the wrist down: large fills get darker.
    @Environment(\.isLuminanceReduced) private var dimmed

    private var tinted: Bool { renderingMode != .fullColor }
    private var labelColor: Color { tinted ? .white : Palette.primary }

    var body: some View {
        // Two layers: a tinted face draws the first in its accent color and the second in white.
        ZStack {
            Canvas { ctx, size in data(ctx, Layout(window, style, size)) }.widgetAccentable()
            Canvas { ctx, size in marks(ctx, Layout(window, style, size)) }
        }
    }

    /// A time written on the chart.
    struct TimeLabel { var text: String; var at: CGPoint }

    /// Where things go, in points.
    struct Layout {
        let w: TideCurrentWindow, size: CGSize
        let lo: Double, hi: Double
        /// The bottom of the plot, above the row of labels if there is one.
        let bottom: CGFloat
        /// The tide curve's highest and lowest points.
        let curveTop: CGFloat, curveBottom: CGFloat
        /// The fastest current's bar, and the widest ribbon.
        let fullBar: CGFloat
        static let maxRibbon: CGFloat = 11
        static let labelWidth: CGFloat = 38, labelHeight: CGFloat = 12
        static let ring: CGFloat = 4.5

        init(_ w: TideCurrentWindow, _ style: WideStyle, _ size: CGSize) {
            self.w = w; self.size = size
            lo = w.samples.map(\.tide).min() ?? 0
            hi = max(w.samples.map(\.tide).max() ?? 1, lo + 0.1)
            bottom = style == .bars ? size.height : size.height - Self.labelHeight - 1
            fullBar = bottom * 0.42
            switch style {
            case .ribbon: curveTop = Self.maxRibbon / 2 + 1; curveBottom = bottom - Self.maxRibbon / 2 - 1
            case .bars: curveTop = Self.ring + 1; curveBottom = bottom - fullBar - 10
            case .text: curveTop = Self.ring + 1; curveBottom = bottom - 5
            }
        }
        func x(_ t: Date) -> CGFloat { size.width * CGFloat(t.timeIntervalSince(w.start) / w.end.timeIntervalSince(w.start)) }
        func y(_ tide: Double) -> CGFloat { curveBottom - CGFloat((tide - lo) / (hi - lo)) * (curveBottom - curveTop) }
        func point(_ s: TideCurrentWindow.Sample) -> CGPoint { CGPoint(x: x(s.t), y: y(s.tide)) }

        var marker: CGPoint { CGPoint(x: x(w.time), y: y(w.tide(at: w.time))) }

        private func row(_ events: [Event]) -> [(Event, CGFloat)] {
            let next = events.firstIndex { $0.t > w.time }
            let xs = TideCurrentWindow.place(events.map { Double(x($0.t)) }, width: Double(Self.labelWidth), total: Double(size.width), first: next)
            return zip(events, xs).compactMap { e, x in x.map { (e, CGFloat($0)) } }
        }

        /// The ribbon's highs and lows: under a high and over a low, inside the curve's bend.
        var tideLabels: [TimeLabel] {
            row(w.tideEvents).map { e, x in
                let off = Self.maxRibbon / 2 + Self.labelHeight / 2 + 1
                return TimeLabel(text: Parsers.clock(e.t), at: CGPoint(x: x, y: y(e.v) + (e.type == "H" ? off : -off)))
            }.filter { abs($0.at.x - marker.x) > Self.labelWidth / 2 + 2 }
        }

        /// The ribbon's slacks, under the plot.
        var slackLabels: [TimeLabel] {
            row(w.currentEvents.filter { $0.type == "slack" }).map { e, x in
                TimeLabel(text: Parsers.clock(e.t), at: CGPoint(x: x, y: size.height - Self.labelHeight / 2))
            }
        }
    }

    private func color(_ direction: Int) -> Color { direction > 0 ? Palette.flood : Palette.ebb }

    // MARK: - The tide and the current

    private func data(_ context: GraphicsContext, _ l: Layout) {
        var ctx = context
        ctx.clip(to: Path(CGRect(origin: .zero, size: l.size)))
        let points = window.samples.map(l.point)
        guard points.count > 1 else { return }
        let curve = Path { $0.addLines(points) }
        let line = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
        switch style {
        case .ribbon:
            for run in window.runs { ribbon(ctx, l, run) }
        case .bars:
            bars(ctx, l)
            ctx.stroke(curve, with: .color(tinted ? .white : Palette.tideLabel), style: line)
        case .text:
            for run in window.runs { shade(ctx, l, run) }
            ctx.stroke(curve, with: .color(tinted ? .white : Palette.tideLabel), style: line)
        }
        // Clear space for the ring and the times, which are in the layer above.
        var hole = ctx
        hole.blendMode = .destinationOut
        dot(hole, l.marker, radius: Layout.ring + 2, color: .black)
        if style == .ribbon {
            for t in l.tideLabels {
                hole.fill(Path(roundedRect: CGRect(x: t.at.x - Layout.labelWidth / 2, y: t.at.y - Layout.labelHeight / 2,
                                                   width: Layout.labelWidth, height: Layout.labelHeight), cornerRadius: 3), with: .color(.black))
            }
        }
    }

    /// The tide curve, thicker where the current is faster. It's widened at right angles to the
    /// curve, so steep parts don't look thinner than flat ones.
    private func ribbon(_ ctx: GraphicsContext, _ l: Layout, _ run: TideCurrentWindow.Run) {
        let pts = run.samples.map(l.point)
        guard pts.count > 1 else { return }
        var top: [CGPoint] = [], bottom: [CGPoint] = []
        for (i, p) in pts.enumerated() {
            let a = pts[max(0, i - 1)], b = pts[min(pts.count - 1, i + 1)]
            let d = max(hypot(b.x - a.x, b.y - a.y), 0.01)
            let half = (1 + (Layout.maxRibbon - 1) * CGFloat(abs(run.samples[i].current ?? 0) / window.fastest)) / 2
            let n = CGPoint(x: -(b.y - a.y) / d * half, y: (b.x - a.x) / d * half)
            top.append(CGPoint(x: p.x - n.x, y: p.y - n.y))
            bottom.append(CGPoint(x: p.x + n.x, y: p.y + n.y))
        }
        let shape = Path { $0.addLines(top + bottom.reversed()); $0.closeSubpath() }
        if tinted && run.direction < 0 {
            ctx.stroke(shape, with: .color(.white), style: StrokeStyle(lineWidth: 1.3, lineJoin: .round))
        } else {
            ctx.fill(shape, with: .color(color(run.direction).opacity(dimmed ? 0.7 : 1)))
        }
    }

    /// A bar each half hour, all up from the same baseline.
    private func bars(_ ctx: GraphicsContext, _ l: Layout) {
        let slot = l.size.width * CGFloat(TideCurrentWindow.barStep / window.end.timeIntervalSince(window.start))
        let width = slot - 1.5
        for b in window.bars {
            let slack = abs(b.v) < Glance.slack
            let h = max(1.5, l.fullBar * CGFloat(abs(b.v) / window.fastest))
            let rect = CGRect(x: l.x(b.t) - width / 2, y: l.bottom - h, width: width, height: h)
            if tinted && b.v < 0 && !slack && h > 3 {
                ctx.stroke(Path(rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(.white), lineWidth: 1)
            } else {
                ctx.fill(Path(rect), with: .color((slack || h <= 3 ? Palette.primary : color(b.v >= 0 ? 1 : -1)).opacity(dimmed ? 0.7 : 1)))
            }
        }
    }

    /// The area under the tide curve, stronger where the current is faster. A gap shows each slack.
    private func shade(_ ctx: GraphicsContext, _ l: Layout, _ run: TideCurrentWindow.Run) {
        guard let first = run.samples.first, let last = run.samples.last, run.samples.count > 1 else { return }
        let from = l.point(first).x, to = l.point(last).x
        guard to > from else { return }
        let base = tinted ? Color.white : color(run.direction)
        let stops = run.samples.map { s in
            Gradient.Stop(color: base.opacity(abs(s.current ?? 0) / window.fastest * (dimmed ? 0.45 : 0.75)), location: (l.point(s).x - from) / (to - from))
        }
        let area = Path { $0.addLines(run.samples.map(l.point) + [CGPoint(x: to, y: l.bottom), CGPoint(x: from, y: l.bottom)]); $0.closeSubpath() }
        ctx.fill(area, with: .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: from, y: 0), endPoint: CGPoint(x: to, y: 0)))
    }

    // MARK: - Lines, times, arrows and the marker

    private func marks(_ ctx: GraphicsContext, _ l: Layout) {
        guard window.samples.count > 1 else { return }
        func vertical(_ x: CGFloat, _ from: CGFloat, _ to: CGFloat) -> Path {
            Path { $0.move(to: CGPoint(x: x, y: from)); $0.addLine(to: CGPoint(x: x, y: to)) }
        }
        func write(_ s: String, _ p: CGPoint, anchor: UnitPoint = .center) {
            ctx.draw(Text(s).font(.system(size: smallestText, weight: .medium)).foregroundStyle(labelColor), at: p, anchor: anchor)
        }
        switch style {
        case .ribbon:
            for t in l.tideLabels + l.slackLabels { write(t.text, t.at) }
            // From each slack's pinch down to its time.
            for e in window.currentEvents where e.type == "slack" {
                ctx.stroke(vertical(l.x(e.t), l.y(window.tide(at: e.t)) + 3, l.bottom), with: .color(.white.opacity(0.45)), lineWidth: 1)
            }
        case .bars:
            break
        case .text:
            for h in window.hourLines {
                let x = l.x(h.t)
                ctx.stroke(vertical(x, 0, l.size.height), with: .color(.white.opacity(0.35)), lineWidth: 1)
                if x < l.size.width - 22 { write(h.label, CGPoint(x: x + 3, y: l.size.height - Layout.labelHeight / 2), anchor: .leading) }
            }
        }
        if style != .ribbon {
            for e in window.tideEvents { dot(ctx, CGPoint(x: l.x(e.t), y: l.y(e.v)), radius: 2.5, color: labelColor) }
        }
        arrows(ctx, l)
        marker(ctx, l)
    }

    private func dot(_ ctx: GraphicsContext, _ p: CGPoint, radius r: CGFloat, color: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(color))
    }

    /// An arrow at each peak: right for flood, left for ebb.
    private func arrows(_ ctx: GraphicsContext, _ l: Layout) {
        for e in window.currentEvents where e.type != "slack" {
            let dir: CGFloat = e.type == "flood" ? 1 : -1
            let x = min(max(l.x(e.t), 6), l.size.width - 6)
            let curve = l.y(window.tide(at: e.t))
            let y: CGFloat
            switch style {
            case .bars: y = l.bottom - l.fullBar * CGFloat(abs(e.v) / window.fastest) - 5
            case .text: y = min(curve + 9, l.bottom - 4)
            case .ribbon:
                // On the side of the ribbon with more room.
                let off = Layout.maxRibbon / 2 + 5
                y = curve > (l.curveTop + l.curveBottom) / 2 ? curve - off : curve + off
                // A time is there already: the header and the ribbon's fill still give the direction.
                if l.tideLabels.contains(where: { abs($0.at.x - x) < Layout.labelWidth / 2 + 5 && abs($0.at.y - y) < 10 }) { continue }
            }
            if abs(x - l.marker.x) < 7 { continue }
            let arrow = Path {
                $0.move(to: CGPoint(x: x - 4 * dir, y: y)); $0.addLine(to: CGPoint(x: x + 4 * dir, y: y))
                $0.move(to: CGPoint(x: x + 1 * dir, y: y - 3)); $0.addLine(to: CGPoint(x: x + 4 * dir, y: y))
                $0.addLine(to: CGPoint(x: x + 1 * dir, y: y + 3))
            }
            ctx.stroke(arrow, with: .color(labelColor), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
    }

    /// A line at the time, with a ring on the tide curve.
    private func marker(_ ctx: GraphicsContext, _ l: Layout) {
        let p = l.marker, r = Layout.ring
        let color = traveling ? Palette.travel : Color.white
        let line = Path {
            $0.move(to: CGPoint(x: p.x, y: 0)); $0.addLine(to: CGPoint(x: p.x, y: max(0, p.y - r)))
            $0.move(to: CGPoint(x: p.x, y: p.y + r)); $0.addLine(to: CGPoint(x: p.x, y: l.bottom))
        }
        ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.5, dash: traveling ? [4, 3] : []))
        ctx.stroke(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(color), lineWidth: 2)
        dot(ctx, p, radius: 1.5, color: color)
    }
}

/// The current's wavy arrow, as on the iPhone. A tinted face colors it.
struct CurrentArrow: View {
    let glance: Glance
    let size: CGFloat
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let full = renderingMode == .fullColor
        let img = WavyArrow.image(direction: glance.direction, color: UIColor(full ? glance.currentColor : .white),
                                  size: size, tilt: glance.tilt, length: glance.length)
        Image(uiImage: full ? img : img.withRenderingMode(.alwaysTemplate)).widgetAccentable().accessibilityHidden(true)
    }
}
