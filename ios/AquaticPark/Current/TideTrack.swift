import SwiftUI

/// The tide over the whole data range, drawn once into its scroll view's content, like
/// `CurrentTrack`: `start` at `x0`, `pph` points per hour. The marker is drawn over it.
struct TideTrack: View, Equatable {
    let hilo: [Event]
    let curve: [Point]
    let start: Date
    let x0: CGFloat
    let pph: CGFloat

    var body: some View {
        Canvas(rendersAsynchronously: true) { ctx, size in draw(ctx, size) }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let top: CGFloat = 18, bottom = size.height - 20
        // An axis over the track's whole width, so x(t) = x0 + hours × pph.
        let end = start.addingTimeInterval(Double((size.width - x0) / pph) * 3600)
        let begin = start.addingTimeInterval(-Double(x0 / pph) * 3600)
        let axis = TimeAxis(range: begin...end, left: 0, right: size.width)
        ctx.timeGrid(axis, top: top, bottom: bottom, labelY: bottom + 4) { $0 % 6 == 0 }
        guard curve.count >= 2 else { return }
        let scale = TideScale(curve: curve, height: size.height)
        // 0 ft, behind the curve.
        ctx.hLine(y: scale.y(0), left: 0, right: size.width, color: Palette.divider)

        var line = Path(), area = Path()
        var lastX: CGFloat = 0
        for p in curve {
            let pt = CGPoint(x: axis.x(p.t), y: scale.y(p.v))
            if line.isEmpty { line.move(to: pt); area.move(to: CGPoint(x: pt.x, y: bottom)) } else { line.addLine(to: pt) }
            area.addLine(to: pt); lastX = pt.x
        }
        area.addLine(to: CGPoint(x: lastX, y: bottom)); area.closeSubpath()
        ctx.fill(area, with: .linearGradient(Gradient(colors: [Palette.tide.opacity(110 / 255), Palette.tide.opacity(10 / 255)]),
                                             startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom)))
        ctx.stroke(line, with: .color(Palette.tide), lineWidth: 2.5)
        // The high and low labels are drawn over the track by TideLabels, so they can stay on screen.
    }
}
