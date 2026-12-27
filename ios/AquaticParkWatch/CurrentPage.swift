import SwiftUI

/// The current, with the chart and what's next.
struct CurrentPage: View {
    let moment: WatchMoment
    @Binding var scrub: CrownScrub
    let now: Date
    let dataEnd: Date?
    private var g: Glance { moment.glance }

    var body: some View {
        // The width decides how every time on the page is written.
        GeometryReader { geo in
            page(short: WatchTimes.short(moment.upcoming, width: geo.size.width)).frame(width: geo.size.width, height: geo.size.height)
        }
        .padding(.horizontal, 4)
        .modifier(CrownTime(scrub: $scrub, now: now, dataEnd: dataEnd))
    }

    private func page(short: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            TimeLabel(scrub: $scrub, time: moment.time, now: now, short: short)
            // The arrow goes first on a small watch: the words say the direction too.
            ViewThatFits(in: .horizontal) {
                header(38, words: 15, arrow: true)
                header(38, words: 15); header(34, words: 14); header(30, words: 13); header(26, words: smallestText)
            }
            .foregroundStyle(g.currentColor)
            TideCurrentChart(window: moment.chart, traveling: scrub.traveling).padding(.vertical, 2)
            ForEach(Array(moment.upcoming.enumerated()), id: \.offset) { _, e in
                ViewThatFits(in: .horizontal) { row(e, 15, short); row(e, 14, short); row(e, 13, short); row(e, smallestText, short) }
            }
        }
    }

    /// "2.0 kt" with "building ebb".
    private func header(_ size: CGFloat, words: CGFloat, arrow: Bool = false) -> some View {
        HStack(spacing: 6) {
            Text(g.current.map { String(format: "%.1f", abs($0)) } ?? "–")
                .font(.system(size: size, weight: .semibold, design: .rounded)).monospacedDigit()
            VStack(alignment: .leading, spacing: 0) {
                Text(g.current == nil ? "No data" : "kt")
                if let kind = g.kind { Text(kind.lowercased()) }
            }
            .font(.system(size: words, weight: .semibold, design: .rounded))
            if arrow { Spacer(minLength: 0); CurrentArrow(glance: g, size: 32) }
        }
        .lineLimit(1)
    }

    /// "Max ebb 2.7 kt   2:49 pm", or "2:49p" when it's short.
    private func row(_ e: Event, _ size: CGFloat, _ short: Bool) -> some View {
        HStack(spacing: 0) {
            Text(WatchMoment.name(e))
            Spacer(minLength: 7)
            Text(WatchTimes.text(e.t, short: short)).monospacedDigit()
        }
        .font(.system(size: size, weight: .medium)).foregroundStyle(e.color).lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}
