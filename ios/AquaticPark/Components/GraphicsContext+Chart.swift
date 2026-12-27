import SwiftUI

extension GraphicsContext {
    /// Text with a soft dark halo so it reads over lines and fills.
    func haloText(_ s: String, at p: CGPoint, anchor: UnitPoint = .center, color: Color, size: CGFloat = 12, weight: Font.Weight = .regular) {
        // The label with its dark ring, drawn once into an image and kept, so a scroll frame only
        // copies an image. Laying the text out again (five times, for the ring) every frame was the
        // biggest cost of scrolling the charts.
        // Canvas draws on the main thread.
        let img = MainActor.assumeIsolated { HaloTextCache.image(s, color: color, size: size, weight: weight) }
        let origin = CGPoint(x: p.x - img.size.width * anchor.x, y: p.y - img.size.height * anchor.y)
        draw(Image(uiImage: img), in: CGRect(origin: origin, size: img.size))
    }

    /// Dashed line marking the real now while time traveling.
    func nowLine(x: CGFloat, top: CGFloat, bottom: CGFloat) {
        var p = Path()
        p.move(to: CGPoint(x: x, y: top)); p.addLine(to: CGPoint(x: x, y: bottom))
        stroke(p, with: .color(.white.opacity(0.45)), lineWidth: 1)
    }

    /// The scrub marker: solid white at now, dashed amber while time traveling.
    func marker(from a: CGPoint, to b: CGPoint, traveling: Bool) {
        var p = Path(); p.move(to: a); p.addLine(to: b)
        stroke(p, with: .color(traveling ? Palette.travel : .white),
               style: StrokeStyle(lineWidth: traveling ? 2 : 1.5, lineCap: .round, dash: traveling ? [6, 4] : []))
    }

    func vLine(x: CGFloat, top: CGFloat, bottom: CGFloat, color: Color, width: CGFloat = 1) {
        var p = Path()
        p.move(to: CGPoint(x: x, y: top)); p.addLine(to: CGPoint(x: x, y: bottom))
        stroke(p, with: .color(color), lineWidth: width)
    }

    func hLine(y: CGFloat, left: CGFloat, right: CGFloat, color: Color, width: CGFloat = 1) {
        var p = Path()
        p.move(to: CGPoint(x: left, y: y)); p.addLine(to: CGPoint(x: right, y: y))
        stroke(p, with: .color(color), lineWidth: width)
    }

    /// Day lines (midnight) and lighter grid lines, with labels under the chart.
    func timeGrid(_ axis: TimeAxis, top: CGFloat, bottom: CGFloat, labelY: CGFloat, every: (Int) -> Bool) {
        for (t, hr) in axis.hours(where: every) {
            let x = axis.x(t)
            vLine(x: x, top: top, bottom: bottom, color: hr == 0 ? Palette.divider : Palette.grid)
            draw(Text(hourTickLabel(t, hr)).font(.system(size: 11)).foregroundStyle(Palette.secondary),
                 at: CGPoint(x: x, y: labelY), anchor: .top)
        }
    }
}
