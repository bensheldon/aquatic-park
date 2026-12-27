import SwiftUI

private extension GraphicsContext {
    /// A peak's speed over its time, outside the curve, whose peak is at `x`.
    func peakLabels(_ e: Event, x: CGFloat, y: CGFloat) {
        let ebbSide = e.v < 0
        let color = ebbSide ? Palette.ebb : Palette.flood
        let px = x + (ebbSide ? -5 : 5)
        let anchor: UnitPoint = ebbSide ? .trailing : .leading
        let speed = String(format: "%.1f kt", abs(e.v))
        haloText(ebbSide ? "← " + speed : speed + " →", at: CGPoint(x: px, y: y - 7), anchor: anchor, color: color, size: 11, weight: .semibold)
        haloText(Parsers.clock(e.t), at: CGPoint(x: px, y: y + 7), anchor: anchor, color: Palette.secondary, size: 10)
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
    /// The peaks among these are labeled here.
    let events: [Event]

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, mid = CurrentLayout.mid(width: w), top = CurrentLayout.header
            let half = CurrentLayout.x(Double(maxKt), width: w, maxKt: maxKt) - mid
            for k in 1...maxKt {
                let dx = half * CGFloat(k) / CGFloat(maxKt)
                ctx.draw(Text("\(k)").font(.system(size: 11)).foregroundStyle(Palette.ebb), at: CGPoint(x: mid - dx, y: top - 6), anchor: .bottom)
                ctx.draw(Text("\(k)").font(.system(size: 11)).foregroundStyle(Palette.flood), at: CGPoint(x: mid + dx, y: top - 6), anchor: .bottom)
            }
            ctx.draw(Text("← Ebb").font(.system(size: 11)).foregroundStyle(Palette.ebb), at: CGPoint(x: CurrentLayout.gutter + BoxStyle.padding, y: 0), anchor: .topLeading)
            ctx.draw(Text("Flood →").font(.system(size: 11)).foregroundStyle(Palette.flood), at: CGPoint(x: w - BoxStyle.padding, y: 0), anchor: .topTrailing)

            let ny = top + markerY
            let traveling = markerColor != .white
            let nowY = ny + CGFloat(AppClock.now().timeIntervalSince(marker) / 3600) * pph
            // The marker line, and the line at now, leave a gap where they would cross a peak's labels.
            var line = ctx, nowLine = ctx
            for e in events where e.type != "slack" {
                let y = markerY + CGFloat(e.t.timeIntervalSince(marker) / 3600) * pph
                guard let labels = CurrentLayout.peakLabels(y: y, viewport: size.height - top) else { continue }
                let x = CurrentLayout.x(e.v, width: w, maxKt: maxKt)
                var c = ctx
                c.opacity = labels.opacity
                c.peakLabels(e, x: x, y: top + labels.y)
                let gap = Path(CGRect(x: e.v < 0 ? x - CurrentLayout.labelsWidth : x + 3, y: top + labels.y - 14, width: 49, height: 28))
                if CurrentLayout.lineCrosses(labelsAt: labels.y, lineY: markerY) { line.clip(to: gap, options: .inverse) }
                if CurrentLayout.lineCrosses(labelsAt: labels.y, lineY: nowY - top) { nowLine.clip(to: gap, options: .inverse) }
            }
            // While time traveling, a line marks the real now, where it's on screen.
            if traveling, nowY > top, nowY < size.height { nowLine.hLine(y: nowY, left: CurrentLayout.gutter, right: w, color: .white.opacity(0.45)) }
            line.marker(from: CGPoint(x: CurrentLayout.gutter, y: ny), to: CGPoint(x: w, y: ny), traveling: traveling)
            let v = Parsers.interp(curve, at: marker)
            let dx = CurrentLayout.x(v, width: w, maxKt: maxKt)
            ctx.fill(Path(ellipseIn: CGRect(x: dx - 4, y: ny - 4, width: 8, height: 8)), with: .color(markerColor))
        }
        .allowsHitTesting(false)
    }
}
