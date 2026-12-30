import SwiftUI

/// One swim: when, then the conditions predicted for its start, or those now once it has started.
struct ScheduleRow: View {
    let occurrence: ScheduleOccurrence
    let glance: Glance
    let now: Date
    let fahrenheit: Bool
    /// It has edits that the user hasn't saved.
    var isEdited = false
    @Environment(\.screenLayout) private var layout

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(Self.when(occurrence.start, now: now)).font(.headline).foregroundStyle(Palette.primary)
                    // Wraps rather than being cut off beside a long label.
                    .fixedSize(horizontal: false, vertical: true)
                    // Beside an open editor there's less room, so the label wraps first.
                    .layoutPriority(layout.isWide ? 1 : 0)
                if isEdited {
                    Image(systemName: "pencil").font(.headline).foregroundStyle(Palette.control).accessibilityLabel("Edit schedule")
                }
                Spacer()
                // The schedule: "Lunch swim, Weekdays". A one-time swim's date is already above.
                Text(occurrence.session.repeats ? occurrence.session.wrappingSummary : (occurrence.session.label.isEmpty ? "Once" : occurrence.session.label))
                    .font(.subheadline).foregroundStyle(Palette.secondary)
                    // A long one wraps too, so nothing is cut off.
                    .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                    // Room for a word or two on each line.
                    .frame(minWidth: layout.isWide ? 100 : nil, alignment: .trailing)
            }
            if let speed = glance.speedText {
                // One line, a little tighter or smaller where it doesn't fit, such as on a small iPhone.
                ViewThatFits(in: .horizontal) {
                    current(speed, spacing: 8, next: .subheadline).lineLimit(1)
                    current(speed, spacing: 5, next: .subheadline).lineLimit(1)
                    current(speed, spacing: 5, next: .footnote).lineLimit(1)
                    current(speed, spacing: 8, next: .subheadline)
                }
            }
            // Further ahead, the weather may reach a swim before the current does.
            if glance.speedText != nil || glance.windKt != nil {
                let parts = glance.scheduleParts(now: now, fahrenheit: fahrenheit)
                if let first = parts.first {
                    parts.dropFirst().reduce(first.styled) { Text("\($0)\u{00A0}· \($1.styled)") }
                        .font(.subheadline).foregroundStyle(Palette.primary)
                        .accessibilityLabel(parts.map { $0.spoken ?? $0.text }.joined(separator: ", "))
                }
            } else {
                Text("Conditions come closer to the time").font(.subheadline).foregroundStyle(Palette.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    /// The current at the start, then the next slack or peak.
    private func current(_ speed: String, spacing: CGFloat, next font: Font) -> some View {
        HStack(spacing: spacing) {
            Image(uiImage: WavyArrow.image(direction: glance.direction, color: UIColor(glance.color), size: 22, tilt: glance.tilt, length: glance.length))
                .accessibilityHidden(true)
            // Colored by the current, as on the Current tab.
            Text(speed).font(.body.weight(.semibold)).foregroundStyle(glance.color)
            Text(glance.kindAfterSpeed ?? "").foregroundStyle(glance.direction == 0 ? Palette.primary : glance.color)
            Spacer(minLength: 0)
            if let next = glance.nextText { Text(next).font(font).foregroundStyle(Palette.secondary) }
        }
    }

    /// "Today 4:00 pm", or "Started 4:00 pm" after it starts, as its Live Activity says.
    static func when(_ start: Date, now: Date) -> String {
        (start < now ? "Started" : day(start, now: now)) + " " + Glance.clock(start)
    }

    /// "Today", "Tomorrow", or "Thu, Dec 24".
    static func day(_ t: Date, now: Date) -> String {
        let cal = Schedule.calendar
        if cal.isDate(t, inSameDayAs: now) { return "Today" }
        if let tomorrow = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(t, inSameDayAs: tomorrow) { return "Tomorrow" }
        return dayFormatter.string(from: t)
    }
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = sfTimeZone; f.dateFormat = "EEE, MMM d"; return f
    }()
}
