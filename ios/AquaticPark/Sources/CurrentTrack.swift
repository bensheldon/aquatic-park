import SwiftUI

/// The Current tab's chart in two layers, so a scroll frame doesn't redraw the curve:
/// - `CurrentTrack`: the whole curve, drawn once into the scroll view's content. The scroll view
///   moves it natively, so it can't lag the finger.
/// - `CurrentOverlay`: what depends on the selected time (the marker, the dot, the peaks' labels, the
///   speed scale along the top), drawn over it. It's small and cheap.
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

    /// The tide panel's height under the current: 160 points, or less on a small iPhone, so the current
    /// chart isn't too short. `available` is the room for both.
    static func panelHeight(available: CGFloat) -> CGFloat { min(160, (available * 0.3).rounded()) }

    /// Where a time label on the left starts: at the box's padding, or nearer the edge where a wide one
    /// would run into the chart or a peak's labels. `peaks`: each ebb peak's `x` and `y` in the chart.
    static func timeLabelX(width: CGFloat, y: CGFloat, ebbPeaks peaks: [CGPoint]) -> CGFloat {
        // A peak's labels can be held inside the chart, 14 points from the peak.
        let near = peaks.filter { abs($0.y - y) < 2 * labelsReach + 7 }.map { $0.x - labelsWidth }
        let end = min(gutter, near.min() ?? gutter) - 3
        return max(0, min(BoxStyle.padding, end - width))
    }

    /// From a peak to the far side of its labels.
    static let labelsWidth: CGFloat = 52

    /// Half the height of a peak's two labels, its speed over its time.
    private static let labelsReach: CGFloat = 14

    /// Where the labels of a peak at `y` go. Near the top or bottom they're held inside
    /// for up to `shift` points, then fade out, like the tide's. Nil when they don't show.
    static func peakLabels(y: CGFloat, viewport: CGFloat) -> (y: CGFloat, opacity: Double)? {
        let shift: CGFloat = 14, fade: CGFloat = 5
        let held = min(max(y, labelsReach), viewport - labelsReach), over = abs(y - held)
        guard over < shift + fade else { return nil }
        return (held, over <= shift ? 1 : Double(1 - (over - shift) / fade))
    }

    /// Whether a line across the chart would cross the speed or the time of the peak labels at `y`. It passes
    /// between them when they're level with it.
    static func lineCrosses(labelsAt y: CGFloat, lineY: CGFloat) -> Bool {
        let d = abs(y - lineY)
        return d > 1 && d < labelsReach + 1
    }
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

/// The tide charts' scale. There's room under the lowest tide for its label, so the curve never runs through
/// one: a high's is above the curve and a low's is under it.
struct TideScale {
    static let top: CGFloat = 18, axis: CGFloat = 20, labelRoom: CGFloat = 17
    private let lo: Double, span: Double, low: CGFloat

    init(curve: [Point], height: CGFloat) {
        let v = curve.map(\.v)
        lo = v.min() ?? 0
        span = max((v.max() ?? 0) - lo, 0.5)
        low = height - Self.axis - Self.labelRoom
    }

    func y(_ v: Double) -> CGFloat { low - (low - Self.top) * CGFloat((v - lo) / span) }
    /// The middle of the label of a high or low.
    func labelY(_ v: Double, high: Bool) -> CGFloat { y(v) + (high ? -10 : 10) }
}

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
        // The same insets as TideChart.
        let top: CGFloat = 18, bottom = size.height - 20
        // An axis over the track's whole width, so x(t) = x0 + hours × pph.
        let end = start.addingTimeInterval(Double((size.width - x0) / pph) * 3600)
        let begin = start.addingTimeInterval(-Double(x0 / pph) * 3600)
        let axis = TimeAxis(range: begin...end, left: 0, right: size.width)
        ctx.timeGrid(axis, top: top, bottom: bottom, labelY: bottom + 4) { $0 % 6 == 0 }
        guard curve.count >= 2 else { return }
        let scale = TideScale(curve: curve, height: size.height)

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
