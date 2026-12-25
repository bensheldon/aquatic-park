import SwiftUI

// MARK: - Tide

/// Tide at Pier 41 as a filled blue curve over the window, with high/low times and a now line.
struct TideCard: View {
    let hilo: [Event]
    let curve: [Point]
    let now: Date
    /// Chart window; defaults to 12 h back to 36 h ahead. `now` is drawn as the white marker line.
    var range: ClosedRange<Date>?

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel("Tide")
                Text(nextTurns).font(.system(size: 15)).foregroundStyle(Palette.primary).lineLimit(1)
                Spacer()
                SectionLabel("Pier 41")
            }
        } content: {
            TideChart(hilo: hilo, curve: curve, marker: now, range: range ?? Window.range(now: now))
                .frame(height: 170)
                .accessibilityLabel("Tide chart. \(nextTurns)")
        }
    }

    var nextTurns: String {
        hilo.filter { $0.t > now }.prefix(2)
            .map { ($0.type == "H" ? "High " : "Low ") + Parsers.clock($0.t) }
            .joined(separator: " · ")
    }
}

/// The tide curve alone, so the detail view can reuse it.
struct TideChart: View {
    let hilo: [Event]
    let curve: [Point]
    let marker: Date
    let range: ClosedRange<Date>
    var markerColor: Color = .white

    var body: some View {
        Canvas { ctx, size in draw(ctx, size) }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let top: CGFloat = 18, bottom = size.height - 20
        let axis = TimeAxis(range: range, left: 0, right: size.width)
        ctx.timeGrid(axis, top: top, bottom: bottom, labelY: bottom + 4) { $0 % 6 == 0 }
        guard curve.count >= 2 else { return }
        let scale = TideScale(curve: curve, height: size.height)

        var line = Path(), area = Path()
        var lastX: CGFloat = 0
        for p in curve where axis.contains(p.t) {
            let pt = CGPoint(x: axis.x(p.t), y: scale.y(p.v))
            if line.isEmpty { line.move(to: pt); area.move(to: CGPoint(x: pt.x, y: bottom)) } else { line.addLine(to: pt) }
            area.addLine(to: pt); lastX = pt.x
        }
        area.addLine(to: CGPoint(x: lastX, y: bottom)); area.closeSubpath()
        ctx.fill(area, with: .linearGradient(Gradient(colors: [Palette.tide.opacity(110 / 255), Palette.tide.opacity(10 / 255)]),
                                             startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom)))
        ctx.stroke(line, with: .color(Palette.tide), lineWidth: 2.5)

        let nx = axis.x(marker)
        if markerColor != .white { ctx.nowLine(x: axis.x(AppClock.now()), top: top, bottom: bottom) }
        ctx.marker(from: CGPoint(x: nx, y: top - 4), to: CGPoint(x: nx, y: bottom), traveling: markerColor != .white)
        for e in hilo where axis.contains(e.t) {
            let x = min(max(axis.x(e.t), 26), size.width - 26)
            let isHigh = e.type == "H"
            let ly = scale.labelY(e.v, high: isHigh)
            ctx.haloText((isHigh ? "H " : "L ") + Parsers.clock(e.t), at: CGPoint(x: x, y: ly), color: Palette.tideLabel)
        }
    }
}

// MARK: - Weather over a window (for the panel under the current)

/// Weather over `range`: daylight shading (day, civil and nautical twilight, night),
/// cloud cover hanging from the top, fog haze,
/// sky icons every 3 hours, rain bars, temperature and dashed wind, plus the scrub marker.
struct WeatherChart: View {
    let tempF: [Point]
    let rainPct: [Point]
    let windMph: [Point]
    var skyCover: [Point] = []
    var hours: [HourForecast] = []
    /// Water temperature, drawn on the same scale as the air temperature. Optional.
    var waterTempF: [Point] = []
    let marker: Date
    let range: ClosedRange<Date>
    var markerColor: Color = .white
    /// Temperature ticks on the left, wind ticks on the right.
    var axisLabels = false
    /// Redraws when the °F/°C toggle changes.
    @AppStorage(Temperature.key) private var temperatureUnit = ""
    private var fahrenheit: Bool { Temperature.fahrenheit(saved: temperatureUnit) }

    var body: some View { Canvas { ctx, size in draw(ctx, size) } }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let iconY: CGFloat = 9
        let top: CGFloat = 22, bottom = size.height - 20
        let axis = TimeAxis(range: range, left: 0, right: size.width)
        let span = range.upperBound.timeIntervalSince(range.lowerBound)
        let pph = size.width / CGFloat(span / 3600)

        // Daylight: one horizontal gradient, brighter the higher the sun, from night (clear)
        // through nautical and civil twilight to day.
        var stops: [Gradient.Stop] = []
        let step: TimeInterval = 300
        var t = range.lowerBound
        while t <= range.upperBound {
            stops.append(.init(color: Self.daylight(Sun.altitude(at: t)), location: t.timeIntervalSince(range.lowerBound) / span))
            t += step
        }
        ctx.fill(Path(CGRect(x: 0, y: top, width: size.width, height: bottom - top)),
                 with: .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: size.width, y: 0)))

        // Cloud cover hangs down from the top of the chart (100% = 40% of its height).
        let clouds = skyCover.filter { $0.t >= range.lowerBound.addingTimeInterval(-3600) && $0.t <= range.upperBound }
        if clouds.count >= 2 {
            var path = Path()
            path.move(to: CGPoint(x: axis.x(clouds[0].t), y: top))
            for p in clouds { path.addLine(to: CGPoint(x: axis.x(p.t), y: top + (bottom - top) * 0.4 * CGFloat(p.v / 100))) }
            path.addLine(to: CGPoint(x: axis.x(clouds.last!.t), y: top))
            path.closeSubpath()
            ctx.fill(path, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.08)]),
                                                 startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: top + (bottom - top) * 0.4)))
        }
        // Fog: a haze over the lower chart for foggy hours.
        for h in hours where axis.contains(h.t) && h.sky.lowercased().contains("fog") {
            ctx.fill(Path(CGRect(x: axis.x(h.t), y: top + (bottom - top) * 0.45, width: pph, height: (bottom - top) * 0.55)),
                     with: .color(Color.white.opacity(0.10)))
        }

        // Fixed scales over all loaded data so the lines don't rescale while scrubbing.
        // Air and water temperature share one scale, so they can be compared.
        let temps = (tempF + waterTempF).map(\.v)
        let lowest = temps.min() ?? 0, highest = temps.max() ?? 0, pad = max(2, (highest - lowest) * 0.15)
        let lo = lowest - pad, hi = highest + pad
        func y(_ v: Double) -> CGFloat { bottom - (bottom - top) * CGFloat((v - lo) / (hi - lo)) }
        let maxMph = max(15, (windMph.map(\.v).max() ?? 0) * 1.15)
        func wy(_ v: Double) -> CGFloat { bottom - (bottom - top) * 0.85 * CGFloat(v / maxMph) }

        // The axis labels come first, because every line leaves a gap where it would cross one.
        var lines = ctx
        func axisLabel(_ s: String, at p: CGPoint, anchor: UnitPoint) {
            // Same size and style as the time labels under the chart.
            let text = ctx.resolve(Text(s).font(.system(size: 11)).foregroundStyle(Palette.secondary))
            let size = text.measure(in: CGSize(width: 100, height: 40))
            ctx.draw(text, at: p, anchor: anchor)
            // The gap reaches the chart's edge, so no scrap of a line is left between the label and the edge.
            let gap = CGRect(x: p.x - size.width * anchor.x, y: p.y - size.height * anchor.y, width: size.width, height: size.height)
                .insetBy(dx: -4, dy: 0)
            lines.clip(to: Path(gap), options: .inverse)
        }
        var ticks: [CGFloat] = []
        if axisLabels, tempF.count >= 2 {
            // Ticks at round values in the unit shown: every 5°F, or every 2°C.
            let step = fahrenheit ? 5.0 : 2.0
            let highShown = Temperature.value(hi, fahrenheit: fahrenheit)
            var v = (Temperature.value(lo, fahrenheit: fahrenheit) / step).rounded(.up) * step
            while v <= highShown {
                let ty = y(fahrenheit ? v : v * 9 / 5 + 32)
                if ty > top + 8, ty < bottom - 6 {
                    ticks.append(ty)
                    axisLabel(String(format: "%.0f", v) + (fahrenheit ? "°F" : "°C"), at: CGPoint(x: 4, y: ty - 2), anchor: .bottomLeading)
                }
                v += step
            }
        }
        if axisLabels, windMph.count >= 2 {
            // Wind ticks in knots on the right.
            let maxKt = maxMph * 0.868976
            let step = maxKt > 25 ? 10.0 : 5.0
            var kt = step
            while kt < maxKt {
                let wyKt = wy(kt / 0.868976)
                if wyKt > top + 8 { axisLabel("\(Int(kt)) kt", at: CGPoint(x: size.width - 4, y: wyKt - 2), anchor: .bottomTrailing) }
                kt += step
            }
        }

        lines.timeGrid(axis, top: top, bottom: bottom, labelY: bottom + 4) { $0 % 6 == 0 }
        for p in rainPct where axis.contains(p.t) && p.v > 0 {
            let h = (bottom - top) * CGFloat(p.v / 100)
            ctx.fill(Path(CGRect(x: axis.x(p.t), y: bottom - h, width: max(1, pph - 1), height: h)), with: .color(Palette.rain))
        }
        for ty in ticks { lines.hLine(y: ty, left: 0, right: size.width, color: Palette.grid) }
        if tempF.count >= 2 {
            for (series, color) in [(waterTempF, Palette.waterTemp), (tempF, Palette.temp)] {
                var path = Path()
                for p in series where axis.contains(p.t) {
                    let pt = CGPoint(x: axis.x(p.t), y: y(p.v))
                    if path.isEmpty { path.move(to: pt) } else { path.addLine(to: pt) }
                }
                lines.stroke(path, with: .color(color), lineWidth: 2.5)
            }
        }
        if windMph.count >= 2 {
            var path = Path()
            for p in windMph where axis.contains(p.t) {
                let pt = CGPoint(x: axis.x(p.t), y: wy(p.v))
                if path.isEmpty { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            lines.stroke(path, with: .color(Palette.wind), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 3]))
        }

        // Sky icons every 3 hours along the top.
        var cal = Calendar(identifier: .gregorian); cal.timeZone = sfTimeZone
        for h in hours where axis.contains(h.t) && cal.component(.hour, from: h.t) % 3 == 0 {
            let img = Image(systemName: symbol(for: h.sky, at: h.t)).renderingMode(.original)
            var c = ctx
            c.opacity = 0.9
            c.draw(c.resolve(img), in: CGRect(x: axis.x(h.t) - 8, y: iconY - 8, width: 16, height: 16))
        }
        let traveling = markerColor != .white
        if traveling { lines.nowLine(x: axis.x(AppClock.now()), top: top, bottom: bottom) }
        ctx.marker(from: CGPoint(x: axis.x(marker), y: top - 4), to: CGPoint(x: axis.x(marker), y: bottom), traveling: traveling)
    }

    /// Background for a sun altitude: night is clear; nautical twilight a deep indigo; civil
    /// twilight a sunset coral; day a slightly warm white.
    static func daylight(_ alt: Double) -> Color {
        if alt >= 0 { return Palette.rgb(0xE6, 0xE2, 0xD6, 0.20 + 0.10 * min(1, alt / 30)) }
        if alt >= -6 { return Palette.rgb(0xF0, 0x8A, 0x60, 0.30 + 0.08 * (alt + 6) / 6) }
        if alt >= -12 { return Palette.rgb(0x6A, 0x6E, 0xD0, 0.12 + 0.16 * (alt + 12) / 6) }
        return Palette.rgb(0x4A, 0x55, 0xA0, 0)
    }
}

/// Water temperature over `range` with the scrub marker. Past now, it's a forecast.
struct WaterTempChart: View {
    /// Redraws when the °F/°C toggle changes.
    @AppStorage(Temperature.key) private var temperatureUnit = ""
    /// Reading it here, in the view, is what makes the view redraw when it changes.
    private var fahrenheit: Bool { Temperature.fahrenheit(saved: temperatureUnit) }
    let history: [Point]
    /// City water quality samples, drawn as fading color behind the temperature.
    var samples: [CitySample] = []
    /// The city says the beach is safe. Otherwise a sample that passed isn't green.
    var safe = false
    let marker: Date
    let range: ClosedRange<Date>
    var markerColor: Color = .white

    var body: some View {
        let f = fahrenheit // read in the view, so a unit change redraws the chart
        Canvas { ctx, size in _ = f; draw(ctx, size) }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let top: CGFloat = 12, bottom = size.height - 20
        let axis = TimeAxis(range: range, left: 0, right: size.width)
        ctx.timeGrid(axis, top: top, bottom: bottom, labelY: bottom + 4) { $0 % 6 == 0 }
        if history.count >= 2 {
            var lo = history.map(\.v).min()!, hi = history.map(\.v).max()!
            let pad = max(0.5, (hi - lo) * 0.2); lo -= pad; hi += pad
            func y(_ v: Double) -> CGFloat { bottom - (bottom - top) * CGFloat((v - lo) / (hi - lo)) }
            var line = Path(), area = Path()
            for p in history where axis.contains(p.t) {
                let pt = CGPoint(x: axis.x(p.t), y: y(p.v))
                if line.isEmpty { line.move(to: pt); area.move(to: CGPoint(x: pt.x, y: bottom)) } else { line.addLine(to: pt) }
                area.addLine(to: pt)
            }
            if let last = history.last(where: { axis.contains($0.t) }) {
                area.addLine(to: CGPoint(x: axis.x(last.t), y: bottom)); area.closeSubpath()
                ctx.fill(area, with: .linearGradient(Gradient(colors: [Palette.waterTemp.opacity(0.35), Palette.waterTemp.opacity(0.03)]),
                                                     startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom)))
                ctx.stroke(line, with: .color(Palette.waterTemp), lineWidth: 2)
                // A dot at now. The line runs into the forecast.
                let now = AppClock.now()
                if axis.contains(now), let first = history.first, first.t <= now {
                    let v = Parsers.interp(history, at: now)
                    ctx.fill(Path(ellipseIn: CGRect(x: axis.x(now) - 3, y: y(v) - 3, width: 6, height: 6)), with: .color(Palette.waterTemp))
                }
            }
            // Scale hints at the left.
            ctx.haloText(Temperature.degrees(hi - pad, digits: fahrenheit ? 0 : 1, fahrenheit: fahrenheit), at: CGPoint(x: 4, y: y(hi - pad)), anchor: .leading, color: Palette.secondary, size: 10)
            ctx.haloText(Temperature.degrees(lo + pad, digits: fahrenheit ? 0 : 1, fahrenheit: fahrenheit), at: CGPoint(x: 4, y: y(lo + pad)), anchor: .leading, color: Palette.secondary, size: 10)
        }
        // Water quality: a strip along the bottom in each sample's color, from its sample day,
        // fading as the result gets older.
        let strip: CGFloat = 5
        // Only under the temperature line, so the strip is as wide as the chart's data.
        let drawn = history.filter { axis.contains($0.t) }
        let from = drawn.first?.t ?? range.lowerBound
        let to = drawn.last?.t ?? range.upperBound
        for band in QualityBand.bands(samples, until: range.upperBound) where band.end > from && band.start < to {
            let a = max(band.start, from), b = min(band.end, to)
            let color = band.over ? Palette.red : safe ? Palette.green : Palette.secondary
            let rect = CGRect(x: axis.x(a), y: bottom - strip, width: max(1, axis.x(b) - axis.x(a)), height: strip)
            ctx.fill(Path(rect), with: .linearGradient(
                Gradient(colors: [color.opacity(QualityBand.opacity(age: a.timeIntervalSince(band.start))),
                                  color.opacity(QualityBand.opacity(age: b.timeIntervalSince(band.start)))]),
                startPoint: CGPoint(x: rect.minX, y: 0), endPoint: CGPoint(x: rect.maxX, y: 0)))
        }
        let traveling = markerColor != .white
        if traveling { ctx.nowLine(x: axis.x(AppClock.now()), top: top, bottom: bottom) }
        ctx.marker(from: CGPoint(x: axis.x(marker), y: top - 4), to: CGPoint(x: axis.x(marker), y: bottom), traveling: traveling)
    }
}

// MARK: - Currents

/// The current southwest of Alcatraz, drawn like the photo frame's sidebar: time runs top to bottom over the
/// same window as the tide chart, ebb (green) extends left of the slack line, flood (blue) right.
struct CurrentCard: View {
    let curve: [Point]
    let events: [Event]
    let now: Date

    private var v: Double { Parsers.interp(curve, at: now) }
    private var isSlack: Bool { abs(v) < 0.2 }
    private var stateColor: Color { isSlack ? .white : v >= 0 ? Palette.flood : Palette.ebb }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SectionLabel("Current · Alcatraz SW")
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.secondary)
                }
                if curve.isEmpty {
                    Text("—").foregroundStyle(Palette.secondary)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(String(format: "%.1f kt", abs(v))).font(.system(size: 28, weight: .bold)).foregroundStyle(stateColor)
                        Text(isSlack ? "slack" : v >= 0 ? "flood" : "ebb").font(.system(size: 17)).foregroundStyle(stateColor)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            if let s = events.first(where: { $0.t > now && $0.type == "slack" }) {
                                Text("Slack \(Parsers.clock(s.t))")
                            }
                            if let m = events.first(where: { $0.t > now && $0.type != "slack" }) {
                                Text("Max \(m.type) \(String(format: "%.1f", abs(m.v))) · \(Parsers.clock(m.t))")
                            }
                        }
                        .font(.system(size: 14)).foregroundStyle(Palette.primary)
                    }
                }
            }
        } content: {
            CurrentChart(curve: curve, events: events, marker: now, range: Window.range(now: now))
                .frame(height: chartHeight)
                .accessibilityLabel("Current chart")
        }
    }

    var chartHeight: CGFloat = 460

    func chartHeight(_ h: CGFloat) -> CurrentCard { var c = self; c.chartHeight = h; return c }
}

/// The vertical current chart alone. `marker` is the white line; `maxKt` fixes the scale
/// (otherwise it fits the window's peak).
struct CurrentChart: View {
    let curve: [Point]
    let events: [Event]
    let marker: Date
    let range: ClosedRange<Date>
    var maxKt: Int?
    var markerColor: Color = .white

    var body: some View {
        Canvas { ctx, size in draw(ctx, size) }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let now = marker
        let v = Parsers.interp(curve, at: now)
        let gutter: CGFloat = 34, room: CGFloat = 36
        let top: CGFloat = 40, bottom = size.height - 4
        let left = gutter + room, right = size.width - room
        let mid = (left + right) / 2, half = (right - left) / 2
        let r = range
        func y(_ t: Date) -> CGFloat { top + (bottom - top) * CGFloat(t.timeIntervalSince(r.lowerBound) / r.upperBound.timeIntervalSince(r.lowerBound)) }
        let pts = curve.filter { r.contains($0.t) }
        let peak = pts.map { abs($0.v) }.max() ?? 0
        let maxKt = self.maxKt ?? max(1, Int(ceil(peak)))
        func x(_ v: Double) -> CGFloat { mid + half * CGFloat(max(-Double(maxKt), min(Double(maxKt), v)) / Double(maxKt)) }

        // Knot grid and direction labels.
        for k in 1...maxKt {
            let dx = half * CGFloat(k) / CGFloat(maxKt)
            ctx.vLine(x: mid - dx, top: top, bottom: bottom, color: Color.white.opacity(40 / 255))
            ctx.vLine(x: mid + dx, top: top, bottom: bottom, color: Color.white.opacity(40 / 255))
            ctx.draw(Text("\(k)").font(.system(size: 11)).foregroundStyle(Palette.ebb), at: CGPoint(x: mid - dx, y: top - 6), anchor: .bottom)
            ctx.draw(Text("\(k)").font(.system(size: 11)).foregroundStyle(Palette.flood), at: CGPoint(x: mid + dx, y: top - 6), anchor: .bottom)
        }
        ctx.draw(Text("← Ebb").font(.system(size: 11)).foregroundStyle(Palette.ebb), at: CGPoint(x: gutter, y: 0), anchor: .topLeading)
        ctx.draw(Text("Flood →").font(.system(size: 11)).foregroundStyle(Palette.flood), at: CGPoint(x: size.width, y: 0), anchor: .topTrailing)

        // Time labels every 6 h in the left gutter; day lines across.
        let axis = TimeAxis(range: r, left: 0, right: 1)
        for (t, hr) in axis.hours(where: { $0 % 6 == 0 }) {
            if hr == 0 { ctx.hLine(y: y(t), left: gutter, right: size.width, color: Palette.divider) }
            ctx.draw(Text(hourTickLabel(t, hr)).font(.system(size: 11)).foregroundStyle(Palette.secondary), at: CGPoint(x: 0, y: y(t)), anchor: .leading)
        }
        guard let first = pts.first, let last = pts.last else { return }

        // Filled curve split by sign.
        var ebb = Path(), flood = Path(), lineE = Path(), lineF = Path()
        ebb.move(to: CGPoint(x: mid, y: y(first.t))); flood.move(to: CGPoint(x: mid, y: y(first.t)))
        var startedE = false, startedF = false
        for p in pts {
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
        ctx.fill(ebb, with: .linearGradient(Gradient(colors: [Palette.ebb.opacity(110 / 255), Palette.ebb.opacity(8 / 255)]),
                                            startPoint: CGPoint(x: left, y: 0), endPoint: CGPoint(x: mid, y: 0)))
        ctx.fill(flood, with: .linearGradient(Gradient(colors: [Palette.flood.opacity(110 / 255), Palette.flood.opacity(8 / 255)]),
                                              startPoint: CGPoint(x: right, y: 0), endPoint: CGPoint(x: mid, y: 0)))
        ctx.stroke(lineE, with: .color(Palette.ebb), lineWidth: 2.5)
        ctx.stroke(lineF, with: .color(Palette.flood), lineWidth: 2.5)
        ctx.vLine(x: mid, top: top, bottom: bottom, color: Color.white.opacity(110 / 255), width: 1.5)

        // Now line and dot.
        let ny = y(now)
        if markerColor != .white {
            // While time traveling, a dashed line marks the real now.
            ctx.hLine(y: y(AppClock.now()), left: gutter, right: size.width, color: .white.opacity(0.45))
        }
        ctx.marker(from: CGPoint(x: gutter, y: ny), to: CGPoint(x: size.width, y: ny), traveling: markerColor != .white)
        ctx.fill(Path(ellipseIn: CGRect(x: x(v) - 4, y: ny - 4, width: 8, height: 8)), with: .color(markerColor))

        // Peak speed + time outside the curve; slack times on the slack line.
        for e in events where r.contains(e.t) {
            let ey = y(e.t)
            if e.type == "slack" {
                ctx.haloText(Parsers.clock(e.t), at: CGPoint(x: mid, y: ey), color: Palette.primary, size: 10)
            } else {
                let ebbSide = e.v < 0
                let color = ebbSide ? Palette.ebb : Palette.flood
                let px = x(e.v) + (ebbSide ? -5 : 5)
                let anchor: UnitPoint = ebbSide ? .trailing : .leading
                // The arrow points the way the water flows: left on ebb, right on flood.
                let speed = String(format: "%.1f kt", abs(e.v))
                ctx.haloText(ebbSide ? "← " + speed : speed + " →", at: CGPoint(x: px, y: ey - 7), anchor: anchor, color: color, size: 11, weight: .semibold)
                ctx.haloText(Parsers.clock(e.t), at: CGPoint(x: px, y: ey + 7), anchor: anchor, color: Palette.secondary, size: 10)
            }
        }
    }
}

// MARK: - Weather

/// Air temperature line (°F) and chance-of-rain bars over the window, plus an hourly wind/sky strip.
struct WeatherCard: View {
    /// Redraws when the °F/°C toggle changes.
    @AppStorage(Temperature.key) private var temperatureUnit = ""
    /// Reading it here, in the view, is what makes the view redraw when it changes.
    private var fahrenheit: Bool { Temperature.fahrenheit(saved: temperatureUnit) }
    let hours: [HourForecast]
    let tempF: [Point]
    let rainPct: [Point]
    var windMph: [Point] = []
    let now: Date

    /// The scrubbed time; nil while following now. Works like the current/tide charts: the chart
    /// scrolls under a fixed marker, and the header shows that hour.
    @State private var selected: Date?
    @State private var scroll = ScrollPosition()
    @State private var returnTo: Date?
    /// Set while the app moves the scroll view itself, so it doesn't count as the user scrubbing.
    @State private var programmatic = false

    private var time: Date { selected ?? now }
    private var traveling: Bool { abs(time.timeIntervalSince(now)) > 20 * 60 }
    private var hourAtTime: HourForecast? { hours.last(where: { $0.t <= time }) ?? hours.first }

    var body: some View {
        Card {
            header
        } content: {
            HStack(spacing: 14) {
                legend("Temp", Palette.temp)
                legend("Wind kt", Palette.wind, dashed: true)
                legend("Rain chance", Palette.rainLabel)
            }
            .font(.system(size: 11)).foregroundStyle(Palette.secondary)
            GeometryReader { geo in
                let half = geo.size.width / 2
                // The chart and the forecast share one horizontal scroll view, one column per
                // 3 hours, so they always line up. Padding lets either end reach the marker.
                ScrollView(.horizontal) {
                    VStack(alignment: .leading, spacing: 8) {
                        Canvas { ctx, size in draw(ctx, size) }
                            .frame(width: chartWidth, height: 150)
                            .accessibilityLabel("Temperature, wind and chance of rain chart. Scroll to change the time.")
                        HStack(spacing: 0) {
                            ForEach(stripHours, id: \.t) { h in
                                HourCell(hour: h).frame(width: Self.hourWidth * Self.stripStep)
                            }
                        }
                        .padding(.leading, x(stripHours.first?.t ?? range.lowerBound) - Self.hourWidth * Self.stripStep / 2)
                    }
                    .padding(.horizontal, half)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { toggleNow() }
                }
                .scrollIndicators(.hidden)
                .scrollPosition($scroll)
                .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.x }) { _, x in
                    guard !programmatic else { return }
                    selected = date(x)
                }
                .onScrollPhaseChange { _, phase in if phase == .interacting { programmatic = false; returnTo = nil } }
                // Fixed marker in the middle, over the chart.
                .overlay(alignment: .top) {
                    Canvas { ctx, size in
                        ctx.marker(from: CGPoint(x: size.width / 2, y: 0), to: CGPoint(x: size.width / 2, y: size.height), traveling: traveling)
                    }
                    .frame(width: 4, height: 150 - 16)
                    .padding(.top, 12).allowsHitTesting(false)
                }
            }
            .frame(height: 250)
            .onAppear { scroll(to: now, animated: false) }
            .onChange(of: now) { if !traveling { scroll(to: now, animated: false) } }
            .onChange(of: hours.first?.t) { scroll(to: time, animated: false) }
        }
        .toolbar(traveling ? .hidden : .visible, for: .tabBar)
        .animation(.easeInOut(duration: 0.25), value: traveling)
        .sensoryFeedback(.selection, trigger: Int(time.timeIntervalSince1970 / 3600))
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if traveling {
                Text(Self.whenFormatter.string(from: time)).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.travel)
            } else {
                SectionLabel(hourAtTime == nil ? "Weather" : "Air")
            }
            if let h = hourAtTime {
                let temp = tempF.isEmpty ? Double(h.temp) : Parsers.interp(tempF, at: time)
                Text(Temperature.degrees(temp, fahrenheit: fahrenheit)).font(.system(size: 24, weight: .bold)).monospacedDigit().foregroundStyle(Palette.primary)
                Text(h.sky).font(.system(size: 15)).foregroundStyle(Palette.primary).lineLimit(1)
                Spacer()
                if traveling {
                    Button("Now") { jumpToNow() }
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())
                        .foregroundStyle(Palette.primary)
                } else {
                    Label(h.wind + " kt", systemImage: "wind").font(.system(size: 14)).foregroundStyle(Palette.primary).lineLimit(1)
                }
            }
        }
    }

    /// Points per hour in the chart: dense enough to show about a day at once.
    static let hourWidth: CGFloat = 16
    /// Hours between forecast columns under the chart.
    static let stripStep: CGFloat = 3

    /// 12 h of history, then the forecast (at least 36 h ahead).
    private var range: ClosedRange<Date> {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = sfTimeZone
        let start = cal.dateInterval(of: .hour, for: now.addingTimeInterval(-Double(Window.pastHours) * 3600))!.start
        let end = max(now.addingTimeInterval(Double(Window.futureHours) * 3600), (hours.last?.t ?? now).addingTimeInterval(3600))
        return start...end
    }
    private var chartWidth: CGFloat { CGFloat(range.upperBound.timeIntervalSince(range.lowerBound) / 3600) * Self.hourWidth }
    private func x(_ t: Date) -> CGFloat { CGFloat(t.timeIntervalSince(range.lowerBound) / 3600) * Self.hourWidth }
    private func date(_ offset: CGFloat) -> Date { range.lowerBound.addingTimeInterval(Double(offset / Self.hourWidth) * 3600) }
    private var stripHours: [HourForecast] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = sfTimeZone
        return hours.filter { $0.t >= range.lowerBound && $0.t < range.upperBound && cal.component(.hour, from: $0.t) % Int(Self.stripStep) == 0 }
    }

    private func scroll(to t: Date, animated: Bool) {
        let target = min(max(x(t), 0), chartWidth)
        programmatic = true
        if animated {
            withAnimation(.snappy(duration: 0.2)) { scroll.scrollTo(x: target) } completion: { programmatic = false; selected = t }
        } else {
            scroll.scrollTo(x: target)
            selected = nil
            DispatchQueue.main.async { programmatic = false }
        }
    }

    /// Double tap: jump to now; double tap again (without scrolling in between) to go back.
    private func toggleNow() {
        if let back = returnTo { returnTo = nil; scroll(to: back, animated: true) } else { jumpToNow() }
    }

    private func jumpToNow() {
        guard traveling else { return }
        returnTo = time
        selected = nil
        scroll(to: now, animated: true)
    }

    private static let whenFormatter: DateFormatter = {
        let f = DateFormatter(); f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US"); f.dateFormat = "EEE h a"; return f
    }()

    private func legend(_ name: String, _ color: Color, dashed: Bool = false) -> some View {
        HStack(spacing: 4) {
            Capsule().fill(color).frame(width: dashed ? 6 : 12, height: 3)
            if dashed { Capsule().fill(color).frame(width: 6, height: 3) }
            Text(name)
        }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let top: CGFloat = 16, bottom = size.height - 20
        let axis = TimeAxis(range: range, left: 0, right: size.width)
        // Faint line every hour; stronger lines and labels every 6 hours.
        for (t, hr) in axis.hours(where: { $0 % 6 != 0 }) where hr >= 0 {
            ctx.vLine(x: axis.x(t), top: top, bottom: bottom, color: Color.white.opacity(0.07))
        }
        ctx.timeGrid(axis, top: top, bottom: bottom, labelY: bottom + 4) { $0 % 6 == 0 }

        // Rain bars, 0..100% of chart height, one per hour column.
        let barW = Self.hourWidth - 1
        for p in rainPct where p.t >= axis.t0 && p.t < axis.t1 && p.v > 0 {
            let h = (bottom - top) * CGFloat(p.v / 100)
            ctx.fill(Path(CGRect(x: axis.x(p.t) + 1, y: bottom - h, width: barW, height: h)), with: .color(Palette.rain))
        }

        // Temperature line scaled to the window's range.
        let pts = tempF.filter { axis.contains($0.t) }
        var labels: [(String, CGPoint, Color)] = []
        if pts.count >= 2 {
            var lo = pts.map(\.v).min()!, hi = pts.map(\.v).max()!
            let pad = max(2, (hi - lo) * 0.15)
            lo -= pad; hi += pad
            func y(_ v: Double) -> CGFloat { bottom - (bottom - top) * CGFloat((v - lo) / (hi - lo)) }
            var path = Path()
            for (i, p) in pts.enumerated() {
                let pt = CGPoint(x: axis.x(p.t), y: y(p.v))
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            ctx.stroke(path, with: .color(Palette.temp), lineWidth: 2.5)
            let future = pts.filter { $0.t >= now }
            if let hiP = future.max(by: { $0.v < $1.v }), let loP = future.min(by: { $0.v < $1.v }) {
                for (p, isHi) in [(hiP, true), (loP, false)] {
                    let x = min(max(axis.x(p.t), 14), size.width - 14)
                    let ly = isHi ? max(y(p.v) - 10, top + 4) : min(y(p.v) + 10, bottom - 4)
                    labels.append((Temperature.degrees(p.v, fahrenheit: fahrenheit), CGPoint(x: x, y: ly), Palette.tempLabel))
                }
            }
        }
        // Peak rain chance.
        if let peak = rainPct.filter({ $0.t >= now && $0.t < axis.t1 }).max(by: { $0.v < $1.v }), peak.v >= 20 {
            let x = min(max(axis.x(peak.t), 16), size.width - 16)
            labels.append(("\(Int(peak.v.rounded()))%", CGPoint(x: x, y: max(top + 6, bottom - (bottom - top) * CGFloat(peak.v / 100) - 8)), Palette.rainLabel))
        }
        // Wind speed (drawn from mph, labeled in knots), dashed, on its own 0..max scale in the lower part of the chart.
        let wind = windMph.filter { axis.contains($0.t) }
        if wind.count >= 2 {
            let maxMph = max(15, (wind.map(\.v).max() ?? 0) * 1.15)
            func wy(_ v: Double) -> CGFloat { bottom - (bottom - top) * 0.85 * CGFloat(v / maxMph) }
            var path = Path()
            for (i, p) in wind.enumerated() {
                let pt = CGPoint(x: axis.x(p.t), y: wy(p.v))
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            ctx.stroke(path, with: .color(Palette.wind), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 3]))
            if let peak = wind.filter({ $0.t >= now }).max(by: { $0.v < $1.v }) {
                let x = min(max(axis.x(peak.t), 22), size.width - 22)
                labels.append(("\(Parsers.knots(peak.v)) kt", CGPoint(x: x, y: max(wy(peak.v) - 10, top + 4)), Palette.wind))
            }
        }
        // The marker is drawn over the scroll view; while traveling, a dashed line marks now.
        if traveling { ctx.nowLine(x: axis.x(now), top: top, bottom: bottom) }
        for (s, p, c) in labels { ctx.haloText(s, at: p, color: c) }
    }
}

/// One hour of the forecast strip under the weather chart.
struct HourCell: View {
    /// Redraws when the °F/°C toggle changes.
    @AppStorage(Temperature.key) private var temperatureUnit = ""
    /// Reading it here, in the view, is what makes the view redraw when it changes.
    private var fahrenheit: Bool { Temperature.fahrenheit(saved: temperatureUnit) }
    let hour: HourForecast

    var body: some View {
        VStack(spacing: 4) {
            Text(Self.label(hour.t)).font(.system(size: 12)).foregroundStyle(Palette.secondary)
            Image(systemName: symbol(for: hour.sky, at: hour.t)).symbolRenderingMode(.multicolor).font(.system(size: 18)).frame(height: 22)
            Text(Temperature.degrees(Double(hour.temp), fahrenheit: fahrenheit)).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.primary)
            Text(hour.wind).font(.system(size: 10)).foregroundStyle(Palette.primary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(Self.label(hour.t)), \(hour.temp) degrees, \(hour.sky), wind \(hour.wind) knots")
    }

    static func label(_ t: Date) -> String {
        formatter.string(from: t).lowercased().replacingOccurrences(of: "m", with: "")
    }
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = sfTimeZone
        f.dateFormat = "ha"
        return f
    }()
}

/// Rough SF Symbol for an NWS shortForecast.
func symbol(for sky: String, at t: Date) -> String {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = sfTimeZone
    let hr = cal.component(.hour, from: t)
    let night = hr < 7 || hr >= 18
    let s = sky.lowercased()
    if s.contains("thunder") { return "cloud.bolt.rain.fill" }
    if s.contains("snow") { return "cloud.snow.fill" }
    if s.contains("rain") || s.contains("shower") || s.contains("drizzle") { return "cloud.rain.fill" }
    if s.contains("fog") || s.contains("haze") { return "cloud.fog.fill" }
    if s.contains("partly") || s.contains("mostly sunny") || s.contains("mostly clear") { return night ? "cloud.moon.fill" : "cloud.sun.fill" }
    if s.contains("cloudy") || s.contains("overcast") { return "cloud.fill" }
    if s.contains("wind") || s.contains("breez") { return "wind" }
    return night ? "moon.stars.fill" : "sun.max.fill"
}
