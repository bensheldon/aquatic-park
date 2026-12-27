import SwiftUI

/// The tide's high and low labels, redrawn every frame over the track, each shown only while it
/// fits on screen. They're cached images (see `haloText`), so this is cheap.
struct TideLabels: View {
    let hilo: [Event]
    let curve: [Point]
    let marker: Date
    let pph: CGFloat

    var body: some View {
        Canvas { ctx, size in
            let mid = (size.width / 2).rounded()
            guard curve.count >= 2 else { return }
            let scale = TideScale(curve: curve, height: size.height)
            for e in hilo {
                let ex = mid + CGFloat(e.t.timeIntervalSince(marker) / 3600) * pph
                // A label rides with its high or low. Near the edge it's held in for up to `shift`
                // points to stay readable, then fades out over the next `fade` points.
                // The edge leaves room for the box's rounded corners.
                let edge: CGFloat = 34, shift: CGFloat = 30, fade: CGFloat = 5
                let over = max(edge - ex, ex - (size.width - edge), 0)
                guard over < shift + fade else { continue }
                var c = ctx
                c.opacity = over <= shift ? 1 : Double(1 - (over - shift) / fade)
                let x = min(max(ex, edge), size.width - edge)
                let isHigh = e.type == "H"
                let ly = scale.labelY(e.v, high: isHigh)
                c.haloText((isHigh ? "H " : "L ") + Parsers.clock(e.t), at: CGPoint(x: x, y: ly), color: Palette.tideLabel)
            }
        }
        .allowsHitTesting(false)
    }
}
