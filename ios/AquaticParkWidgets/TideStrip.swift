import SwiftUI

/// A small tide chart: the curve filled in the tide's color, from 6 hours before `now` to 18 after,
/// with a line at `now` and a faint one at 0 ft.
struct TideStrip: View {
    let points: [Point]
    let now: Date
    var before: TimeInterval = ConditionsEntry.tideBefore
    var after: TimeInterval = ConditionsEntry.tideAfter

    var body: some View {
        Canvas { ctx, size in
            let points = points.filter { $0.t >= now - before - 600 && $0.t <= now + after + 600 }
            guard points.count > 1 else { return }
            let range = TideRange.showing(points.map(\.v)), lo = range.lowerBound, span = range.upperBound - lo
            let t0 = now - before, t1 = now + after
            func x(_ t: Date) -> CGFloat { CGFloat(t.timeIntervalSince(t0) / t1.timeIntervalSince(t0)) * size.width }
            func y(_ v: Double) -> CGFloat { size.height - 2 - CGFloat((v - lo) / span) * (size.height - 4) }
            var line = Path()
            for (i, p) in points.enumerated() {
                let pt = CGPoint(x: x(p.t), y: y(p.v))
                if i == 0 { line.move(to: pt) } else { line.addLine(to: pt) }
            }
            var fill = line
            fill.addLine(to: CGPoint(x: x(points.last!.t), y: size.height))
            fill.addLine(to: CGPoint(x: x(points.first!.t), y: size.height))
            fill.closeSubpath()
            ctx.clip(to: Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 4))
            // 0 ft, behind the curve.
            ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: y(0))); $0.addLine(to: CGPoint(x: size.width, y: y(0))) },
                       with: .color(Palette.divider), lineWidth: 1)
            ctx.fill(fill, with: .color(Palette.tide.opacity(0.35)))
            ctx.stroke(line, with: .color(Palette.tide), lineWidth: 1.5)
            let nx = x(now), ny = y(Parsers.interp(points, at: now))
            ctx.stroke(Path { $0.move(to: CGPoint(x: nx, y: 0)); $0.addLine(to: CGPoint(x: nx, y: size.height)) },
                       with: .color(Palette.primary.opacity(0.6)), lineWidth: 1)
            ctx.fill(Path(ellipseIn: CGRect(x: nx - 3, y: ny - 3, width: 6, height: 6)), with: .color(Palette.primary))
        }
    }
}
