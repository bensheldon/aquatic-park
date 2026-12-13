import SwiftUI

/// Water temperature plus two quality entries: the city's posting status + weekly lab sample,
/// and the latest Surfrider volunteer sample.
struct WaterCard: View {
    let tempF: Double?
    let tempWhere: String?
    let cityStatus: String?
    let city: CitySample?
    let surfrider: SurfriderSample?
    /// false: just the two quality entries, for the panel under the current.
    var compact = false

    var body: some View {
        if compact { entries.frame(maxWidth: .infinity, alignment: .topLeading) } else { card }
    }

    private var entries: some View {
        VStack(alignment: .leading, spacing: 12) {
            entry(color: cityColor, title: cityLine, hasUnit: city != nil, detail: Parsers.sampledAgo(city?.date))
            entry(color: surfriderColor, title: surfriderLine, hasUnit: surfrider?.value != nil,
                  detail: Parsers.sampledAgo(surfrider?.date))
        }
    }

    private var card: some View {
        Card {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                SectionLabel("Water")
                if let tempF {
                    Text("\(Int(tempF.rounded()))°").font(.system(size: 24, weight: .bold)).foregroundStyle(Palette.big)
                    if let tempWhere { Text(tempWhere).font(.system(size: 13)).foregroundStyle(Palette.faint) }
                } else {
                    Text("—").foregroundStyle(.gray)
                }
            }
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                entry(color: cityColor, title: cityLine, hasUnit: city != nil, detail: Parsers.sampledAgo(city?.date))
                entry(color: surfriderColor, title: surfriderLine, hasUnit: surfrider?.value != nil,
                      detail: Parsers.sampledAgo(surfrider?.date))
            }
        }
    }

    private var cityColor: Color {
        switch cityStatus {
        case "posted": return Palette.amber
        case "discharge": return Palette.red
        case "safe": return city?.over == true ? Palette.red : Palette.green
        default: return .gray
        }
    }

    private var cityLine: String {
        var s = "SFPUC"
        if cityStatus == "posted" { s += " · Posted" }
        if cityStatus == "discharge" { s += " · Discharge" }
        if let city { s += " · \(city.value)" }
        return s
    }

    private var surfriderColor: Color {
        guard let s = surfrider, s.value != nil, !s.stale else { return .gray }
        return s.over ? Palette.red : s.caution ? Palette.amber : Palette.green
    }

    private var surfriderLine: String {
        "Surfrider" + (surfrider?.value.map { " · \(Int($0.rounded()))" } ?? "")
    }

    private func entry(color: Color, title: String, hasUnit: Bool, detail: String?) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(color).frame(width: 16, height: 16).padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(title).font(.system(size: 17)).foregroundStyle(Palette.small)
                    if hasUnit { Text("/100mL").font(.system(size: 12)).foregroundStyle(Palette.faint) }
                }
                if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(Palette.faint) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One overall water-quality verdict from the city's posting status, its latest sample, and Surfrider.
enum WaterQuality {
    case good, caution, unsafe, unknown

    init(cityStatus: String?, city: CitySample?, surfrider: SurfriderSample?) {
        let sr = surfrider.flatMap { $0.value != nil && !$0.stale ? $0 : nil }
        if cityStatus == "discharge" || city?.over == true || sr?.over == true { self = .unsafe }
        else if cityStatus == "posted" || sr?.caution == true { self = .caution }
        else if cityStatus == "safe" || sr != nil { self = .good }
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

    static func waterIcon(color: UIColor, filled: Bool, size: CGFloat = 25) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        let img = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { _ in
            let inset: CGFloat = 1.5
            let rect = CGRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
            let r = rect.width / 2, c = CGPoint(x: rect.midX, y: rect.midY)
            // Water surface a third of the way down: 3.5 shallow waves across the circle's chord
            // there, a dip in the middle, meeting the circle halfway between crest and trough.
            let base = rect.minY + rect.height * 0.33, amp = rect.height * 0.03, periods: CGFloat = 3.5
            let half = sqrt(max(0, r * r - (base - c.y) * (base - c.y)))
            let water = UIBezierPath()
            let steps = 60
            for k in 0...steps {
                let f = CGFloat(k) / CGFloat(steps)
                let p = CGPoint(x: c.x - half + 2 * half * f, y: base + amp * cos((f - 0.5) * periods * 2 * .pi))
                if k == 0 { water.move(to: p) } else { water.addLine(to: p) }
            }
            let a0 = atan2(base - c.y, half)
            water.addArc(withCenter: c, radius: r, startAngle: a0, endAngle: .pi - a0, clockwise: true)
            water.close()
            color.setFill(); color.setStroke()
            if filled {
                water.fill()
            } else {
                let circle = UIBezierPath(ovalIn: rect); circle.lineWidth = 1.5; circle.stroke()
                water.lineWidth = 1.5; water.stroke()
            }
        }
        return img.withRenderingMode(.alwaysOriginal)
    }
}

/// The shared wave for the tab icons (current arrow and water circle), so both use the same
/// shape: two full waves across the icon, starting upward.
enum IconWave {
    static let inset: CGFloat = 2
    /// `symmetric`: a cosine, mirror-symmetric about the icon's center (crests at both edges
    /// and the middle), for the water circle. Otherwise a sine starting at the midline, so the
    /// arrow's shaft meets its head.
    static func offset(x: CGFloat, size: CGFloat, symmetric: Bool = false) -> CGFloat {
        let amp = size * 0.07
        let u = (x - inset) / (size - 2 * inset) * 4 * .pi
        return symmetric ? -amp * cos(u) : -amp * sin(u)
    }
}
