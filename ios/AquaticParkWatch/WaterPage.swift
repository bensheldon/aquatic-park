import SwiftUI

/// The water, the air, the wind and the AQI, one per line.
struct WaterPage: View {
    let g: Glance
    let time: Date
    @Binding var scrub: CrownScrub
    let now: Date
    let dataEnd: Date?
    let footer: String?

    var body: some View {
        // Six rows and the time have to fit on the smallest watch.
        VStack(alignment: .leading, spacing: 2) {
            TimeLabel(scrub: $scrub, time: time, now: now)
            ForEach(g.watchRows(ahead: scrub.hours > 0, fahrenheit: Temperature.systemFahrenheit), id: \.label) { row($0) }
            Spacer(minLength: 0)
            if let footer { Text(footer).font(.system(size: 13)).foregroundStyle(Palette.secondary).lineLimit(1).minimumScaleFactor(0.9) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .modifier(CrownTime(scrub: $scrub, now: now, dataEnd: dataEnd))
    }

    @ViewBuilder private func row(_ r: WatchRow) -> some View {
        if r.label == "Beach" {
            // The label gives way on the smallest watches, so the warning's age is never cut off.
            ViewThatFits(in: .horizontal) { line(r, 16); line(r, 14.5); line(r, 14.5, gap: 2); line(r, 14.5, label: false) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(g.beach.sentence ?? "")
        } else {
            line(r, 18).accessibilityElement(children: .combine)
        }
    }

    private func line(_ r: WatchRow, _ size: CGFloat, gap: CGFloat = 6, label: Bool = true) -> some View {
        HStack(spacing: gap) {
            if label { Text(r.label).font(.system(size: 15)).foregroundStyle(Palette.secondary).frame(width: 54, alignment: .leading) }
            Dotted(r.value ?? "–", dot: r.value == nil ? nil : r.dot, lessThanSize: 13, symbol: r.symbol)
                .font(.system(size: size, weight: .medium, design: .rounded)).lineLimit(1)
                .minimumScaleFactor(r.label == "Beach" ? 1 : 0.7)
        }
    }
}
