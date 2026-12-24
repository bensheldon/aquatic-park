import SwiftUI
import WidgetKit

/// The smallest text on the watch: Apple's minimum for watchOS.
let smallestText: CGFloat = 12

/// The tide and the current over time, for the wide complication and the watch app.
///
/// On a color face, the current has the app's colors: blue for flood, green for ebb. The tide is
/// white, so its line can't be taken for the flood. Many faces tint everything one color instead.
/// There, flood is solid and ebb is an outline. On every face, an arrow marks each peak: right for
/// flood and left for ebb, as on the iPhone.
struct TideCurrentChart: View {
    let window: TideCurrentWindow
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
            Canvas { ctx, size in data(ctx, Layout(window, size)) }.widgetAccentable()
            Canvas { ctx, size in marks(ctx, Layout(window, size)) }
        }
    }

    /// Where things go, in points.
    struct Layout {
        let w: TideCurrentWindow, size: CGSize
        let lo: Double, hi: Double
        /// The tide curve's highest and lowest points.
        let curveTop: CGFloat, curveBottom: CGFloat
        /// The fastest current's bar.
        let fullBar: CGFloat
        static let ring: CGFloat = 4.5

        init(_ w: TideCurrentWindow, _ size: CGSize) {
            self.w = w; self.size = size
            lo = w.samples.map(\.tide).min() ?? 0
            hi = max(w.samples.map(\.tide).max() ?? 1, lo + 0.1)
            fullBar = size.height * 0.42
            curveTop = Self.ring + 1; curveBottom = size.height - fullBar - 10
        }
        func x(_ t: Date) -> CGFloat { size.width * CGFloat(t.timeIntervalSince(w.start) / w.end.timeIntervalSince(w.start)) }
        func y(_ tide: Double) -> CGFloat { curveBottom - CGFloat((tide - lo) / (hi - lo)) * (curveBottom - curveTop) }
        func point(_ s: TideCurrentWindow.Sample) -> CGPoint { CGPoint(x: x(s.t), y: y(s.tide)) }

        var marker: CGPoint { CGPoint(x: x(w.time), y: y(w.tide(at: w.time))) }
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
        bars(ctx, l)
        ctx.stroke(curve, with: .color(labelColor), style: line)
        // Clear space for the ring, which is in the layer above.
        var hole = ctx
        hole.blendMode = .destinationOut
        dot(hole, l.marker, radius: Layout.ring + 2, color: .black)
    }

    /// A bar each half hour, all up from the same baseline.
    private func bars(_ ctx: GraphicsContext, _ l: Layout) {
        let slot = l.size.width * CGFloat(TideCurrentWindow.barStep / window.end.timeIntervalSince(window.start))
        let width = slot - 1.5
        for b in window.bars {
            let slack = abs(b.v) < Glance.slack
            let h = max(1.5, l.fullBar * CGFloat(abs(b.v) / window.fastest))
            let rect = CGRect(x: l.x(b.t) - width / 2, y: l.size.height - h, width: width, height: h)
            if tinted && b.v < 0 && !slack && h > 3 {
                ctx.stroke(Path(rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(.white), lineWidth: 1)
            } else {
                ctx.fill(Path(rect), with: .color((slack || h <= 3 ? Palette.primary : color(b.v >= 0 ? 1 : -1)).opacity(dimmed ? 0.7 : 1)))
            }
        }
    }

    // MARK: - Highs and lows, arrows and the marker

    private func marks(_ ctx: GraphicsContext, _ l: Layout) {
        guard window.samples.count > 1 else { return }
        for e in window.tideEvents { dot(ctx, CGPoint(x: l.x(e.t), y: l.y(e.v)), radius: 2.5, color: labelColor) }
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
            let y = l.size.height - l.fullBar * CGFloat(abs(e.v) / window.fastest) - 5
            if abs(x - l.marker.x) < 7 { continue }
            let arrow = Path {
                $0.move(to: CGPoint(x: x - 4 * dir, y: y)); $0.addLine(to: CGPoint(x: x + 4 * dir, y: y))
                $0.move(to: CGPoint(x: x + 1 * dir, y: y - 3)); $0.addLine(to: CGPoint(x: x + 4 * dir, y: y))
                $0.addLine(to: CGPoint(x: x + 1 * dir, y: y + 3))
            }
            ctx.stroke(arrow, with: .color(tinted ? .white : color(Int(dir))), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
    }

    /// A line at the time, with a ring on the tide curve.
    private func marker(_ ctx: GraphicsContext, _ l: Layout) {
        let p = l.marker, r = Layout.ring
        let color = traveling ? Palette.travel : Color.white
        let line = Path {
            $0.move(to: CGPoint(x: p.x, y: 0)); $0.addLine(to: CGPoint(x: p.x, y: max(0, p.y - r)))
            $0.move(to: CGPoint(x: p.x, y: p.y + r)); $0.addLine(to: CGPoint(x: p.x, y: l.size.height))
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
