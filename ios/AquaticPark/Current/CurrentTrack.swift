import SwiftUI

/// The curve over the whole data range, `pph` points per hour, with `start` at `y0`.
struct CurrentTrack: View, Equatable {
    let curve: [Point]
    let events: [Event]
    let start: Date
    let y0: CGFloat
    let pph: CGFloat
    let maxKt: Int

    var body: some View {
        Canvas(rendersAsynchronously: true) { ctx, size in draw(ctx, size) }
    }

    private func y(_ t: Date) -> CGFloat { y0 + CGFloat(t.timeIntervalSince(start) / 3600) * pph }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let w = size.width, mid = CurrentLayout.mid(width: w), gutter = CurrentLayout.gutter
        func x(_ v: Double) -> CGFloat { CurrentLayout.x(v, width: w, maxKt: maxKt) }
        let half = x(Double(maxKt)) - mid

        // Knot grid.
        for k in 1...maxKt {
            let dx = half * CGFloat(k) / CGFloat(maxKt)
            ctx.vLine(x: mid - dx, top: 0, bottom: size.height, color: Color.white.opacity(40 / 255))
            ctx.vLine(x: mid + dx, top: 0, bottom: size.height, color: Color.white.opacity(40 / 255))
        }
        guard let first = curve.first, let last = curve.last else { return }

        // Time labels every 6 h in the left gutter; day lines across.
        let axis = TimeAxis(range: first.t...last.t, left: 0, right: 1)
        let ebbPeaks = events.filter { $0.type != "slack" && $0.v < 0 }.map { CGPoint(x: x($0.v), y: y($0.t)) }
        for (t, hr) in axis.hours(where: { $0 % 6 == 0 }) {
            let label = ctx.resolve(Text(hourTickLabel(t, hr)).font(.system(size: 11)).foregroundStyle(Palette.secondary))
            let labelX = CurrentLayout.timeLabelX(width: label.measure(in: CGSize(width: 100, height: 40)).width, y: y(t), ebbPeaks: ebbPeaks)
            if hr == 0 { ctx.hLine(y: y(t), left: gutter, right: w, color: Palette.divider) }
            ctx.draw(label, at: CGPoint(x: labelX, y: y(t)), anchor: .leading)
        }

        // Filled curve split by sign.
        var ebb = Path(), flood = Path(), lineE = Path(), lineF = Path()
        ebb.move(to: CGPoint(x: mid, y: y(first.t))); flood.move(to: CGPoint(x: mid, y: y(first.t)))
        var startedE = false, startedF = false
        for p in curve {
            let px = x(p.v), py = y(p.t)
            ebb.addLine(to: CGPoint(x: min(px, mid), y: py))
            flood.addLine(to: CGPoint(x: max(px, mid), y: py))
            if p.v < 0 {
                if startedE { lineE.addLine(to: CGPoint(x: px, y: py)) } else { lineE.move(to: CGPoint(x: px, y: py)); startedE = true }
                startedF = false
            } else {
                if startedF { lineF.addLine(to: CGPoint(x: px, y: py)) } else { lineF.move(to: CGPoint(x: px, y: py)); startedF = true }
                startedE = false
            }
        }
        ebb.addLine(to: CGPoint(x: mid, y: y(last.t))); ebb.closeSubpath()
        flood.addLine(to: CGPoint(x: mid, y: y(last.t))); flood.closeSubpath()
        let left = x(-Double(maxKt)), right = x(Double(maxKt))
        ctx.fill(ebb, with: .linearGradient(Gradient(colors: [Palette.ebb.opacity(110 / 255), Palette.ebb.opacity(8 / 255)]),
                                            startPoint: CGPoint(x: left, y: 0), endPoint: CGPoint(x: mid, y: 0)))
        ctx.fill(flood, with: .linearGradient(Gradient(colors: [Palette.flood.opacity(110 / 255), Palette.flood.opacity(8 / 255)]),
                                              startPoint: CGPoint(x: right, y: 0), endPoint: CGPoint(x: mid, y: 0)))
        ctx.stroke(lineE, with: .color(Palette.ebb), lineWidth: 2.5)
        ctx.stroke(lineF, with: .color(Palette.flood), lineWidth: 2.5)
        ctx.vLine(x: mid, top: 0, bottom: size.height, color: Color.white.opacity(110 / 255), width: 1.5)

        // Slack times on the slack line. `CurrentOverlay` labels the peaks, so those labels can stay on screen.
        for e in events {
            let ey = y(e.t)
            if e.type == "slack" {
                ctx.haloText(Parsers.clock(e.t), at: CGPoint(x: mid, y: ey), color: Palette.primary, size: 10)
            }
        }
    }
}
