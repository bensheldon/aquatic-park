import SwiftUI

/// The Current tab's chart in two layers, so a scroll frame doesn't redraw the curve:
/// - `CurrentTrack`: the whole curve, drawn once into the scroll view's content. The scroll view
///   moves it natively, so it can't lag the finger.
/// - `CurrentOverlay`: what depends on the selected time (the marker, the dot, the speed scale
///   along the top), drawn over it. It's small and cheap.
/// Both lay out across the width the same way as `CurrentChart`.
enum CurrentLayout {
    static let gutter: CGFloat = 34, room: CGFloat = 36
    /// Space above the track for the speed scale.
    static let header: CGFloat = 40
    static func x(_ v: Double, width: CGFloat, maxKt: Int) -> CGFloat {
        let left = gutter + room, right = width - room
        let mid = (left + right) / 2, half = (right - left) / 2
        return mid + half * CGFloat(max(-Double(maxKt), min(Double(maxKt), v)) / Double(maxKt))
    }
    static func mid(width: CGFloat) -> CGFloat { (gutter + room + width - room) / 2 }
}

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
        for (t, hr) in axis.hours(where: { $0 % 6 == 0 }) {
            if hr == 0 { ctx.hLine(y: y(t), left: gutter, right: w, color: Palette.divider) }
            ctx.draw(Text(hourTickLabel(t, hr)).font(.system(size: 11)).foregroundStyle(Palette.secondary), at: CGPoint(x: 0, y: y(t)), anchor: .leading)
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

        // Peak speed + time outside the curve; slack times on the slack line.
        for e in events {
            let ey = y(e.t)
            if e.type == "slack" {
                ctx.haloText(Parsers.clock(e.t), at: CGPoint(x: mid, y: ey), color: Palette.primary, size: 10)
            } else {
                let ebbSide = e.v < 0
                let color = ebbSide ? Palette.ebb : Palette.flood
                let px = x(e.v) + (ebbSide ? -5 : 5)
                let anchor: UnitPoint = ebbSide ? .trailing : .leading
                let speed = String(format: "%.1f kt", abs(e.v))
                ctx.haloText(ebbSide ? "← " + speed : speed + " →", at: CGPoint(x: px, y: ey - 7), anchor: anchor, color: color, size: 11, weight: .semibold)
                ctx.haloText(Parsers.clock(e.t), at: CGPoint(x: px, y: ey + 7), anchor: anchor, color: Palette.secondary, size: 10)
            }
        }
    }
}

/// The speed scale along the top, and the marker and dot at the selected time. The track's
/// marker row is `markerY` points below the top of the track.
struct CurrentOverlay: View {
    let curve: [Point]
    let marker: Date
    let maxKt: Int
    let markerY: CGFloat
    let pph: CGFloat
    var markerColor: Color = .white

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, mid = CurrentLayout.mid(width: w), top = CurrentLayout.header
            let half = CurrentLayout.x(Double(maxKt), width: w, maxKt: maxKt) - mid
            for k in 1...maxKt {
                let dx = half * CGFloat(k) / CGFloat(maxKt)
                ctx.draw(Text("\(k)").font(.system(size: 11)).foregroundStyle(Palette.ebb), at: CGPoint(x: mid - dx, y: top - 6), anchor: .bottom)
                ctx.draw(Text("\(k)").font(.system(size: 11)).foregroundStyle(Palette.flood), at: CGPoint(x: mid + dx, y: top - 6), anchor: .bottom)
            }
            ctx.draw(Text("← Ebb").font(.system(size: 11)).foregroundStyle(Palette.ebb), at: CGPoint(x: CurrentLayout.gutter, y: 0), anchor: .topLeading)
            ctx.draw(Text("Flood →").font(.system(size: 11)).foregroundStyle(Palette.flood), at: CGPoint(x: w, y: 0), anchor: .topTrailing)

            let ny = top + markerY
            let traveling = markerColor != .white
            if traveling {
                // While time traveling, a line marks the real now, where it's on screen.
                let nowY = ny + CGFloat(AppClock.now().timeIntervalSince(marker) / 3600) * pph
                if nowY > top, nowY < size.height { ctx.hLine(y: nowY, left: CurrentLayout.gutter, right: w, color: .white.opacity(0.45)) }
            }
            ctx.marker(from: CGPoint(x: CurrentLayout.gutter, y: ny), to: CGPoint(x: w, y: ny), traveling: traveling)
            let v = Parsers.interp(curve, at: marker)
            let dx = CurrentLayout.x(v, width: w, maxKt: maxKt)
            ctx.fill(Path(ellipseIn: CGRect(x: dx - 4, y: ny - 4, width: 8, height: 8)), with: .color(markerColor))
        }
        .allowsHitTesting(false)
    }
}
