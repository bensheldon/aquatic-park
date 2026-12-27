import SwiftUI

/// The marker at the center of a sideways track, and, during time travel, a line at the real now.
struct TrackMarker: View {
    let marker: Date
    let pph: CGFloat
    var markerColor: Color = .white
    var top: CGFloat = 18, bottomInset: CGFloat = 20

    var body: some View {
        Canvas { ctx, size in
            let bottom = size.height - bottomInset, nx = (size.width / 2).rounded()
            let traveling = markerColor != .white
            if traveling {
                let x = nx + CGFloat(AppClock.now().timeIntervalSince(marker) / 3600) * pph
                if x > 0, x < size.width { ctx.nowLine(x: x, top: top, bottom: bottom) }
            }
            ctx.marker(from: CGPoint(x: nx, y: top - 4), to: CGPoint(x: nx, y: bottom), traveling: traveling)
        }
        .allowsHitTesting(false)
    }
}
