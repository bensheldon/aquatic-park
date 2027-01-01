import SwiftUI

/// Weather over `range`: daylight shading (day, civil and nautical twilight, night),
/// cloud cover hanging from the top, fog haze, a bar along the top for a small craft advisory,
/// sky icons every 3 hours, rain bars, temperature, and dashed wind with a
/// band up to its gusts, plus the scrub marker.
struct WeatherChart: View {
    let tempF: [Point]
    let rainPct: [Point]
    let windMph: [Point]
    var gustMph: [Point] = []
    var skyCover: [Point] = []
    var advisories: [SmallCraftAdvisory] = []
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

    /// The height of an advisory's bar.
    private static let advisoryBar: CGFloat = 4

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

        for a in advisories where a.ends > range.lowerBound && a.starts < range.upperBound {
            let from = axis.x(max(a.starts, range.lowerBound)), to = axis.x(min(a.ends, range.upperBound))
            ctx.fill(Path(CGRect(x: from, y: top, width: to - from, height: Self.advisoryBar)), with: .color(Palette.amber))
        }

        // Fixed scales over all loaded data so the lines don't rescale while scrubbing.
        // Air and water temperature share one scale, so they can be compared.
        let temps = (tempF + waterTempF).map(\.v)
        let lowest = temps.min() ?? 0, highest = temps.max() ?? 0, pad = max(2, (highest - lowest) * 0.15)
        let lo = lowest - pad, hi = highest + pad
        func y(_ v: Double) -> CGFloat { bottom - (bottom - top) * CGFloat((v - lo) / (hi - lo)) }
        let maxMph = WindGust.chartTop(wind: windMph, gusts: gustMph)
        func wy(_ v: Double) -> CGFloat { bottom - (bottom - top) * 0.85 * CGFloat(v / maxMph) }

        // The gusts go under every line and label, so the band needs no gaps.
        for band in WindGust.bands(gustMph, wind: windMph) {
            let hours = band.filter { axis.contains($0.t) }
            guard hours.count >= 2 else { continue }
            var path = Path()
            path.addLines(hours.map { CGPoint(x: axis.x($0.t), y: wy($0.gust)) } + hours.reversed().map { CGPoint(x: axis.x($0.t), y: wy($0.wind)) })
            path.closeSubpath()
            ctx.fill(path, with: .color(Palette.wind.opacity(0.28)))
        }

        // The axis labels come first, because every line leaves a gap where it would cross one.
        var lines = ctx
        func axisLabel(_ s: String, at p: CGPoint, anchor: UnitPoint) {
            // On a short chart, the highest label would run into the advisory's bar.
            if !advisories.isEmpty, p.y - 13 < top + Self.advisoryBar { return }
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
