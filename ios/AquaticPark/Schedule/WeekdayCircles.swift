import SwiftUI

/// One row of circles, M T W T F S S, filled on the days a schedule repeats. They share the row's
/// width, and the letters shrink to fit their circle, so all seven fit on a narrow phone and with
/// large text.
struct WeekdayCircles: View {
    let selected: Set<Int>
    let toggle: (Int) -> Void
    var body: some View {
        HStack(spacing: 4) {
            ForEach(Schedule.weekdayOrder, id: \.self) { d in
                let on = selected.contains(d)
                Button { toggle(d) } label: {
                    Text(Schedule.name(d).prefix(1))
                        .fontWeight(.medium)
                        .lineLimit(1)
                        .minimumScaleFactor(0.3)
                        .foregroundStyle(Palette.primary)
                        .padding(6)
                        .frame(maxWidth: 44, maxHeight: 44)
                        .background(Circle().fill(on ? Palette.control : .clear))
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Schedule.name(d))
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("weekday\(d)")
            }
        }
    }
}
