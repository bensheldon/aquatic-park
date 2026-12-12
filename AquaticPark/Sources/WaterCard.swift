import SwiftUI

/// Water temperature plus two quality entries: the city's posting status + weekly lab sample,
/// and the latest Surfrider volunteer sample.
struct WaterCard: View {
    let tempF: Double?
    let tempWhere: String?
    let cityStatus: String?
    let city: CitySample?
    let surfrider: SurfriderSample?

    var body: some View {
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
