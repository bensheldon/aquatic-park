import SwiftUI

/// A plain time dial: tick marks every 15 minutes, taller each hour, labels every 2 hours and
/// the day at midnight. It scrolls under a fixed marker.
struct TimeDial: View {
    let marker: Date
    let range: ClosedRange<Date>
    var markerColor: Color = .white
    /// The part of its height that's under its box: the hours.
    static let underBox: CGFloat = 15

    var body: some View { Canvas { ctx, size in draw(ctx, size) } }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let axis = TimeAxis(range: range, left: 0, right: size.width)
        let base: CGFloat = size.height - 18
        var cal = Calendar(identifier: .gregorian); cal.timeZone = sfTimeZone
        // A wide range (a day, like the charts) gets hourly ticks and a label every 6 hours, like the
        // charts' time labels; a narrow one, 15-minute ticks and a label every 2 hours.
        let wide = range.upperBound.timeIntervalSince(range.lowerBound) > 12 * 3600
        let every = wide ? 6 : 2
        var t = cal.dateInterval(of: .hour, for: range.lowerBound)!.start
        while t <= range.upperBound {
            let x = axis.x(t)
            let minute = cal.component(.minute, from: t), hour = cal.component(.hour, from: t)
            let h: CGFloat = minute == 0 ? (hour % every == 0 ? 22 : (wide ? 10 : 16)) : (minute == 30 ? 10 : 6)
            ctx.vLine(x: x, top: base - h, bottom: base, color: .white.opacity(minute == 0 ? 0.7 : 0.35), width: minute == 0 ? 1.5 : 1)
            if minute == 0 && hour % every == 0 {
                // Plain gray like the charts' time labels, the day at midnight included.
                ctx.draw(Text(hourTickLabel(t, hour)).font(.system(size: 11)).foregroundStyle(Palette.secondary),
                         at: CGPoint(x: x, y: base + 2), anchor: .top)
            }
            t += wide ? 3600 : 15 * 60
        }
        let traveling = markerColor != .white
        if traveling { ctx.nowLine(x: axis.x(AppClock.now()), top: 0, bottom: base) }
        ctx.marker(from: CGPoint(x: axis.x(marker), y: 0), to: CGPoint(x: axis.x(marker), y: base + 2), traveling: traveling)
    }
}
