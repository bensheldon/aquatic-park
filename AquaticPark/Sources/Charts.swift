import SwiftUI

// MARK: - Tide

/// Tide at Pier 41 as a filled blue curve over the window, with high/low times and a now line.
struct TideCard: View {
    let hilo: [Event]
    let curve: [Point]
    let now: Date

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel("Tide")
                Text(nextTurns).font(.system(size: 15)).foregroundStyle(Palette.small).lineLimit(1)
                Spacer()
                SectionLabel("Pier 41")
            }
        } content: {
            Canvas { ctx, size in draw(ctx, size) }
                .frame(height: 170)
                .accessibilityLabel("Tide chart. \(nextTurns)")
        }
    }

    private var nextTurns: String {
        hilo.filter { $0.t > now }.prefix(2)
            .map { ($0.type == "H" ? "High " : "Low ") + Parsers.clock($0.t) }
            .joined(separator: " · ")
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let top: CGFloat = 18, bottom = size.height - 20
        let axis = TimeAxis(now: now, left: 0, right: size.width)
        ctx.timeGrid(axis, top: top, bottom: bottom, labelY: bottom + 4) { $0 % 6 == 0 }
        guard curve.count >= 2 else { return }
        let lo = curve.map(\.v).min()!, hi = curve.map(\.v).max()!
        let range = max(hi - lo, 0.5)
        func y(_ v: Double) -> CGFloat { bottom - (bottom - top) * CGFloat((v - lo) / range) }

        var line = Path(), area = Path()
        var lastX: CGFloat = 0
        for p in curve where axis.contains(p.t) {
            let pt = CGPoint(x: axis.x(p.t), y: y(p.v))
            if line.isEmpty { line.move(to: pt); area.move(to: CGPoint(x: pt.x, y: bottom)) } else { line.addLine(to: pt) }
            area.addLine(to: pt); lastX = pt.x
        }
        area.addLine(to: CGPoint(x: lastX, y: bottom)); area.closeSubpath()
        ctx.fill(area, with: .linearGradient(Gradient(colors: [Palette.tide.opacity(110 / 255), Palette.tide.opacity(10 / 255)]),
                                             startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom)))
        ctx.stroke(line, with: .color(Palette.tide), lineWidth: 2.5)

        let nx = axis.x(now)
        ctx.vLine(x: nx, top: top - 4, bottom: bottom, color: .white, width: 1.5)
        for e in hilo where axis.contains(e.t) {
            let x = min(max(axis.x(e.t), 26), size.width - 26)
            let isHigh = e.type == "H"
            let ly = isHigh ? max(y(e.v) - 10, top + 2) : min(y(e.v) + 10, bottom - 6)
            ctx.haloText((isHigh ? "H " : "L ") + Parsers.clock(e.t), at: CGPoint(x: x, y: ly), color: Palette.tideLabel)
        }
    }
}

// MARK: - Currents

/// Pier 35 current. The Android sidebar runs time top-to-bottom; here time runs left-to-right
/// to match the tide chart: flood (blue) above the slack line, ebb (green) below.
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
                SectionLabel("Current · Pier 35")
                if curve.isEmpty {
                    Text("—").foregroundStyle(.gray)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(String(format: "%.1f kt", abs(v))).font(.system(size: 28, weight: .bold)).foregroundStyle(stateColor)
                        Text(isSlack ? "Slack" : v >= 0 ? "Flood" : "Ebb").font(.system(size: 17)).foregroundStyle(stateColor)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            if let s = events.first(where: { $0.t > now && $0.type == "slack" }) {
                                Text("Slack \(Parsers.clock(s.t))")
                            }
                            if let m = events.first(where: { $0.t > now && $0.type != "slack" }) {
                                Text("Max \(m.type) \(String(format: "%.1f", abs(m.v))) · \(Parsers.clock(m.t))")
                            }
                        }
                        .font(.system(size: 14)).foregroundStyle(Palette.small)
                    }
                }
            }
        } content: {
            Canvas { ctx, size in draw(ctx, size) }
                .frame(height: 190)
                .accessibilityLabel("Current chart")
        }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let gutter: CGFloat = 22
        let top: CGFloat = 26, bottom = size.height - 38, mid = (top + bottom) / 2
        let axis = TimeAxis(now: now, left: gutter, right: size.width)
        ctx.timeGrid(axis, top: top, bottom: bottom, labelY: size.height - 16) { $0 % 6 == 0 }
        guard curve.count >= 2 else { return }

        let peak = curve.filter { axis.contains($0.t) }.map { abs($0.v) }.max() ?? 0
        let maxKt = max(1, Int(ceil(peak)))
        let half = (bottom - top) / 2
        func y(_ v: Double) -> CGFloat { mid - half * CGFloat(max(-Double(maxKt), min(Double(maxKt), v)) / Double(maxKt)) }

        // Knot grid.
        for k in 1...maxKt {
            let dy = half * CGFloat(k) / CGFloat(maxKt)
            ctx.hLine(y: mid - dy, left: gutter, right: size.width, color: Color.white.opacity(40 / 255))
            ctx.hLine(y: mid + dy, left: gutter, right: size.width, color: Color.white.opacity(40 / 255))
            ctx.draw(Text("\(k)").font(.system(size: 11)).foregroundStyle(Palette.flood), at: CGPoint(x: 2, y: mid - dy), anchor: .leading)
            ctx.draw(Text("\(k)").font(.system(size: 11)).foregroundStyle(Palette.ebb), at: CGPoint(x: 2, y: mid + dy), anchor: .leading)
        }
        ctx.draw(Text("FLOOD ↑").font(.system(size: 11)).foregroundStyle(Palette.flood), at: CGPoint(x: size.width, y: 6), anchor: .trailing)
        ctx.draw(Text("EBB ↓").font(.system(size: 11)).foregroundStyle(Palette.ebb), at: CGPoint(x: size.width, y: bottom + 6), anchor: .trailing)

        // Filled curve split by sign.
        var flood = Path(), ebb = Path(), lineF = Path(), lineE = Path()
        var startedF = false, startedE = false
        let pts = curve.filter { axis.contains($0.t) }
        guard let first = pts.first, let last = pts.last else { return }
        flood.move(to: CGPoint(x: axis.x(first.t), y: mid)); ebb.move(to: CGPoint(x: axis.x(first.t), y: mid))
        for p in pts {
            let x = axis.x(p.t), py = y(p.v)
            flood.addLine(to: CGPoint(x: x, y: min(py, mid)))
            ebb.addLine(to: CGPoint(x: x, y: max(py, mid)))
            if p.v >= 0 {
                if startedF { lineF.addLine(to: CGPoint(x: x, y: py)) } else { lineF.move(to: CGPoint(x: x, y: py)); startedF = true }
                startedE = false
            } else {
                if startedE { lineE.addLine(to: CGPoint(x: x, y: py)) } else { lineE.move(to: CGPoint(x: x, y: py)); startedE = true }
                startedF = false
            }
        }
        flood.addLine(to: CGPoint(x: axis.x(last.t), y: mid)); flood.closeSubpath()
        ebb.addLine(to: CGPoint(x: axis.x(last.t), y: mid)); ebb.closeSubpath()
        ctx.fill(flood, with: .linearGradient(Gradient(colors: [Palette.flood.opacity(110 / 255), Palette.flood.opacity(8 / 255)]),
                                              startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: mid)))
        ctx.fill(ebb, with: .linearGradient(Gradient(colors: [Palette.ebb.opacity(110 / 255), Palette.ebb.opacity(8 / 255)]),
                                            startPoint: CGPoint(x: 0, y: bottom), endPoint: CGPoint(x: 0, y: mid)))
        ctx.stroke(lineF, with: .color(Palette.flood), lineWidth: 2.5)
        ctx.stroke(lineE, with: .color(Palette.ebb), lineWidth: 2.5)
        ctx.hLine(y: mid, left: gutter, right: size.width, color: Color.white.opacity(110 / 255), width: 1.5)

        // Now line and dot.
        let nx = axis.x(now)
        ctx.vLine(x: nx, top: top - 4, bottom: bottom, color: .white, width: 1.5)
        ctx.fill(Path(ellipseIn: CGRect(x: nx - 4, y: y(v) - 4, width: 8, height: 8)), with: .color(.white))

        // Peak speeds outside the curve; slack times on the slack line.
        for e in events where axis.contains(e.t) {
            let x = min(max(axis.x(e.t), gutter + 18), size.width - 18)
            if e.type == "slack" {
                ctx.haloText(Parsers.clock(e.t), at: CGPoint(x: x, y: mid), color: .white, size: 10)
            } else {
                let color = e.v < 0 ? Palette.ebb : Palette.flood
                let py = y(e.v)
                let ly = e.v < 0 ? min(py + 9, bottom + 2) : max(py - 9, top - 4)
                ctx.haloText(String(format: "%.1f", abs(e.v)), at: CGPoint(x: x, y: ly), color: color, size: 11, weight: .semibold)
            }
        }
    }
}

// MARK: - Weather

/// Air temperature line (°F) and chance-of-rain bars over the window, plus an hourly wind/sky strip.
struct WeatherCard: View {
    let hours: [HourForecast]
    let tempF: [Point]
    let rainPct: [Point]
    let now: Date

    private var currentHour: HourForecast? { hours.last(where: { $0.t <= now }) ?? hours.first }

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                SectionLabel(currentHour == nil ? "Weather" : "Air")
                if let h = currentHour {
                    Text("\(h.temp)°").font(.system(size: 24, weight: .bold)).foregroundStyle(Palette.big)
                    Text(h.sky).font(.system(size: 15)).foregroundStyle(Palette.small).lineLimit(1)
                    Spacer()
                    Label(h.wind + " mph", systemImage: "wind").font(.system(size: 14)).foregroundStyle(Palette.small).lineLimit(1)
                }
            }
        } content: {
            Canvas { ctx, size in draw(ctx, size) }
                .frame(height: 150)
                .accessibilityLabel("Temperature and chance of rain chart")
            HourlyStrip(hours: hours.filter { $0.t >= now.addingTimeInterval(-3600) }.prefix(24).map { $0 })
        }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let top: CGFloat = 16, bottom = size.height - 20
        let axis = TimeAxis(now: now, left: 0, right: size.width)
        ctx.timeGrid(axis, top: top, bottom: bottom, labelY: bottom + 4) { $0 == 0 || $0 == 12 }

        // Rain bars, 0..100% of chart height.
        let barW = max(1, size.width / CGFloat(Window.pastHours + Window.futureHours) - 1)
        for p in rainPct where p.t >= axis.t0 && p.t < axis.t1 && p.v > 0 {
            let h = (bottom - top) * CGFloat(p.v / 100)
            ctx.fill(Path(CGRect(x: axis.x(p.t), y: bottom - h, width: barW, height: h)), with: .color(Palette.rain))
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
                    labels.append(("\(Int(p.v.rounded()))°", CGPoint(x: x, y: ly), Palette.tempLabel))
                }
            }
        }
        // Peak rain chance.
        if let peak = rainPct.filter({ $0.t >= now && $0.t < axis.t1 }).max(by: { $0.v < $1.v }), peak.v >= 20 {
            let x = min(max(axis.x(peak.t), 16), size.width - 16)
            labels.append(("\(Int(peak.v.rounded()))%", CGPoint(x: x, y: max(top + 6, bottom - (bottom - top) * CGFloat(peak.v / 100) - 8)), Palette.rainLabel))
        }
        ctx.vLine(x: axis.x(now), top: top - 4, bottom: bottom, color: .white, width: 1.5)
        for (s, p, c) in labels { ctx.haloText(s, at: p, color: c) }
    }
}

struct HourlyStrip: View {
    let hours: [HourForecast]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(hours, id: \.t) { h in
                    VStack(spacing: 4) {
                        Text(hourLabel(h.t)).font(.system(size: 12)).foregroundStyle(Palette.label)
                        Image(systemName: symbol(for: h.sky, at: h.t)).symbolRenderingMode(.multicolor).font(.system(size: 18)).frame(height: 22)
                        Text("\(h.temp)°").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.big)
                        Text(h.wind).font(.system(size: 11)).foregroundStyle(Palette.small).lineLimit(1)
                    }
                    .frame(minWidth: 44)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(hourLabel(h.t)), \(h.temp) degrees, \(h.sky), wind \(h.wind) mph")
                }
            }
        }
    }

    private func hourLabel(_ t: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = sfTimeZone
        f.dateFormat = "ha"
        return f.string(from: t).lowercased().replacingOccurrences(of: "m", with: "")
    }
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
