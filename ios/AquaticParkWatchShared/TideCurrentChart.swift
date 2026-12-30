import SwiftUI
import WidgetKit

/// The tide's curve with the current as bristles on it, for the wide complication and the watch app.
///
/// A bristle goes up from the curve for flood and down for ebb, longer where the current is faster.
/// On a color face, flood is blue and ebb is green, as in the app, and the tide is white. Many faces
/// tint everything one color instead, so up and down must be enough to tell flood from ebb.
///
/// The line at 0 ft is dotted, because the bristles start from the tide's curve: a solid line could look
/// like the current's slack.
struct TideCurrentChart: View {
    let window: TideCurrentWindow
    /// The watch app is showing another time than now, so the marker is amber, as on the iPhone.
    var traveling = false
    @Environment(\.widgetRenderingMode) private var renderingMode
    /// The always-on display, with the wrist down: the bristles get darker.
    @Environment(\.isLuminanceReduced) private var dimmed

    private var tinted: Bool { renderingMode != .fullColor }

    var body: some View {
        // A tinted face draws the bristles in its accent color and the rest in white.
        ZStack {
            Canvas { ctx, size in zero(ctx, Layout(window, size)) }
            Canvas { ctx, size in bristles(ctx, Layout(window, size)) }.widgetAccentable()
            Canvas { ctx, size in tide(ctx, Layout(window, size)) }
        }
    }

    /// Where things go, in points.
    struct Layout {
        let w: TideCurrentWindow, size: CGSize
        let lo: Double, hi: Double
        /// The tide curve's highest and lowest points.
        let top: CGFloat, bottom: CGFloat
        /// The fastest current's bristle.
        let longest: CGFloat
        static let bristleWidth: CGFloat = 2.4
        /// From the middle of the tide line to where a bristle starts, so a weak current still shows.
        static let start: CGFloat = 2.8

        init(_ w: TideCurrentWindow, _ size: CGSize) {
            self.w = w; self.size = size
            lo = w.samples.map(\.tide).min() ?? 0
            hi = max(w.samples.map(\.tide).max() ?? 1, lo + 0.1)
            let fit = w.fit(height: size.height, gap: Self.start + Self.bristleWidth / 2)
            top = fit.top; bottom = fit.bottom; longest = fit.longest
        }
        func x(_ t: Date) -> CGFloat { size.width * CGFloat(t.timeIntervalSince(w.start) / w.end.timeIntervalSince(w.start)) }
        func y(_ tide: Double) -> CGFloat { bottom - CGFloat((tide - lo) / (hi - lo)) * (bottom - top) }
        var curve: Path { Path { $0.addLines(w.samples.map { CGPoint(x: x($0.t), y: y($0.tide)) }) } }
        var marker: CGPoint { CGPoint(x: x(w.time), y: y(w.tide(at: w.time))) }
    }

    private func zero(_ ctx: GraphicsContext, _ l: Layout) {
        guard window.samples.count > 1 else { return }
        let y = l.y(0)
        // Each dot is 1 point, less a hair on each side. A dot that ended exactly between two pixels
        // was drawn with or without the second one, depending on rounding, so it varied.
        let hair: CGFloat = 0.01
        ctx.stroke(Path { $0.move(to: CGPoint(x: hair, y: y)); $0.addLine(to: CGPoint(x: l.size.width, y: y)) },
                   with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [1 - 2 * hair, 3 + 2 * hair]))
    }

    private func bristles(_ ctx: GraphicsContext, _ l: Layout) {
        guard window.samples.count > 1 else { return }
        for b in window.bristles where abs(b.v) >= Glance.slack {
            let up: CGFloat = b.v > 0 ? -1 : 1
            let x = l.x(b.t), y = l.y(window.tide(at: b.t)) + up * Layout.start
            let line = Path { $0.move(to: CGPoint(x: x, y: y)); $0.addLine(to: CGPoint(x: x, y: y + up * max(0.1, l.longest * CGFloat(abs(b.v) / window.fastest)))) }
            let color = tinted ? .white : b.v > 0 ? Palette.flood : Palette.ebb
            ctx.stroke(line, with: .color(color.opacity(dimmed ? 0.7 : 1)), style: StrokeStyle(lineWidth: Layout.bristleWidth, lineCap: .round))
        }
        // Clear space for the tide line and the marker, which are in the layer above.
        var hole = ctx
        hole.blendMode = .destinationOut
        hole.stroke(l.curve, with: .color(.black), style: StrokeStyle(lineWidth: 3.2, lineJoin: .round))
        dot(hole, l.marker, radius: 4, color: .black)
    }

    private func tide(_ ctx: GraphicsContext, _ l: Layout) {
        guard window.samples.count > 1 else { return }
        let p = l.marker, color = traveling ? Palette.travel : .white
        ctx.stroke(l.curve, with: .color(tinted ? .white : Palette.primary), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        ctx.stroke(Path { $0.move(to: CGPoint(x: p.x, y: 0)); $0.addLine(to: CGPoint(x: p.x, y: l.size.height)) },
                   with: .color(color.opacity(traveling ? 1 : 0.6)), style: StrokeStyle(lineWidth: 1, dash: traveling ? [4, 3] : []))
        dot(ctx, p, radius: 2.8, color: color)
    }

    private func dot(_ ctx: GraphicsContext, _ p: CGPoint, radius r: CGFloat, color: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(color))
    }
}
