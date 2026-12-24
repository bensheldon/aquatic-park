import SwiftUI

/// One overall water-quality verdict from the city's posting status, its latest sample, and Surfrider.
enum WaterQuality {
    case good, caution, unsafe, unknown

    /// Only good while the city says the beach is safe: a sample alone isn't enough.
    init(beach: BeachStatus, city: CitySample?, surfrider: SurfriderSample?) {
        let sr = surfrider.flatMap { $0.value != nil && !$0.stale ? $0 : nil }
        if beach.warning == .discharge || beach.warning == .closed || city?.over == true || sr?.over == true { self = .unsafe }
        else if beach.warning != nil || sr?.caution == true { self = .caution }
        else if beach.safe { self = .good }
        else { self = .unknown }
    }

    var word: String {
        switch self { case .good: "Good"; case .caution: "Caution"; case .unsafe: "Unsafe"; case .unknown: "" }
    }

    var uiColor: UIColor {
        switch self {
        case .good: UIColor(red: 0x46 / 255, green: 0xA7 / 255, blue: 0x58 / 255, alpha: 1)
        case .caution: UIColor(red: 0xF5 / 255, green: 0xA6 / 255, blue: 0x23 / 255, alpha: 1)
        case .unsafe: UIColor(red: 0xE5 / 255, green: 0x48 / 255, blue: 0x4D / 255, alpha: 1)
        case .unknown: .systemGray
        }
    }

    /// Tab bar icon: a circle whose top ~30% is cut by a wavy water line, in the quality color.
    /// Drawn as `.alwaysOriginal` so the tab bar doesn't tint it. Unknown is an outline.
    @MainActor var tabIcon: UIImage {
        if let cached = Self.iconCache[self] { return cached }
        let img = Self.waterIcon(color: uiColor, filled: self != .unknown)
        Self.iconCache[self] = img
        return img
    }
    @MainActor private static var iconCache: [WaterQuality: UIImage] = [:]

    /// Tab bar icon for air and water: a circle split by the icon wave through its middle, the wave
    /// cut out. The top half is the air quality's color, the bottom half the water quality's. Gray
    /// where there's no data.
    /// `sky`: an SF Symbol name drawn as a white badge over the top right, overlapping the edge.
    @MainActor static func airAndWaterIcon(air: AirQualityCategory?, water: WaterQuality, sky: String? = nil) -> UIImage {
        let top = air.map { UIColor(Palette.aqi($0)) } ?? .systemGray, bottom = water.uiColor
        let key = "\(top.description)|\(bottom.description)|\(sky ?? "")"
        if let cached = airWaterCache[key] { return cached }
        let size: CGFloat = 25
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        let img = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { ctx in
            let cg = ctx.cgContext
            // With a sky badge, the circle shrinks to the bottom left to make room.
            let s: CGFloat = sky == nil ? 1 : 0.8
            cg.saveGState()
            cg.translateBy(x: 0, y: size * (1 - s)); cg.scaleBy(x: s, y: s)
            let inset: CGFloat = 1.5
            let circle = CGRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
            let mid = size / 2, gap = IconWave.lineWidth
            func wave(_ dy: CGFloat) -> CGMutablePath {
                let p = CGMutablePath()
                var x: CGFloat = 0
                p.move(to: CGPoint(x: 0, y: mid + dy + IconWave.offset(-mid, size: size)))
                while x <= size { p.addLine(to: CGPoint(x: x, y: mid + dy + IconWave.offset(x - mid, size: size))); x += 0.1 }
                return p
            }
            cg.addEllipse(in: circle); cg.clip()
            let topP = wave(-gap / 2); topP.addLine(to: CGPoint(x: size, y: 0)); topP.addLine(to: .zero); topP.closeSubpath()
            cg.addPath(topP); cg.setFillColor(top.cgColor); cg.fillPath()
            let botP = wave(gap / 2); botP.addLine(to: CGPoint(x: size, y: size)); botP.addLine(to: CGPoint(x: 0, y: size)); botP.closeSubpath()
            cg.addPath(botP); cg.setFillColor(bottom.cgColor); cg.fillPath()
            cg.restoreGState()
            if let sky, let symbol = UIImage(systemName: sky, withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)) {
                let w = size * 0.58, h = w * symbol.size.height / symbol.size.width
                let box = CGRect(x: size - w, y: 0, width: w, height: h)
                // A dark outline, so the white sky reads over the colors.
                let dark = symbol.withTintColor(UIColor(white: 0.1, alpha: 1), renderingMode: .alwaysOriginal)
                for a in stride(from: 0.0, to: 2 * Double.pi, by: Double.pi / 6) {
                    dark.draw(in: box.offsetBy(dx: 1.1 * cos(a), dy: 1.1 * sin(a)))
                }
                symbol.withTintColor(.white, renderingMode: .alwaysOriginal).draw(in: box)
            }
        }.withRenderingMode(.alwaysOriginal)
        airWaterCache[key] = img
        return img
    }
    @MainActor private static var airWaterCache: [String: UIImage] = [:]

    static func waterIcon(color: UIColor, filled: Bool, size: CGFloat = 25) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        let img = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { _ in
            let inset: CGFloat = 1.5
            let rect = CGRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
            let r = rect.width / 2, c = CGPoint(x: rect.midX, y: rect.midY)
            // Water surface a third of the way down: 3.5 shallow waves (four small crests).
            let base = rect.minY + rect.height * 0.33
            let half = sqrt(max(0, r * r - (base - c.y) * (base - c.y)))
            let wave = UIBezierPath()
            let steps = 60
            for k in 0...steps {
                let f = CGFloat(k) / CGFloat(steps)
                // Centered on a crest, like before: offset measured from the middle of the line.
                let p = CGPoint(x: c.x - half + 2 * half * f, y: base + IconWave.offset((f - 0.5) * 2 * half, size: size))
                if k == 0 { wave.move(to: p) } else { wave.addLine(to: p) }
            }
            // Line art in the quality color: the circle's outline and the wavy water line.
            color.setStroke()
            let circle = UIBezierPath(ovalIn: rect)
            circle.lineWidth = IconWave.lineWidth
            circle.stroke()
            wave.lineWidth = IconWave.lineWidth
            wave.lineCapStyle = .round
            wave.stroke()
            _ = filled
        }
        return img.withRenderingMode(.alwaysOriginal)
    }
}
