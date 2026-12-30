import SwiftUI

/// A row of days, with a circle on the selected one. Swipe it to see more days, and tap one to go there.
/// It takes the place and the height of a navigation bar.
struct DayPicker: View, Equatable {
    let today: Date
    /// The day with the circle.
    let selected: Date
    /// The selected day is still loading, so its date is dim.
    let loading: Bool
    /// The days that can be tapped. The others are gray.
    let available: ClosedRange<Date>?
    let pick: (Date) -> Void

    static let height: CGFloat = 54
    /// Darker than secondary text, so it's clear which days can't be tapped.
    private static let gray = Palette.rgb(0x6E, 0x6E, 0x73)

    /// Leaves out `pick`, so that scrolling a chart doesn't redraw the row on every frame.
    nonisolated static func == (a: DayPicker, b: DayPicker) -> Bool {
        a.today == b.today && a.selected == b.selected && a.loading == b.loading && a.available == b.available
    }

    var body: some View {
        GeometryReader { geo in
            // The row is a little taller than its place, and reaches up beside the status bar. An iPhone
            // with a Home button has no room there, so its row is smaller.
            let compact = geo.safeAreaInsets.top < 40
            let margin: CGFloat = 9, shown = Self.shown(width: geo.size.width)
            ScrollViewReader { row in
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(PickerDays.all(today: today), id: \.self) { day in
                            button(day, compact: compact).frame(width: (geo.size.width - 2 * margin) / CGFloat(shown))
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .contentMargins(.horizontal, margin, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                // On a closed iPhone Duo, the row would run on under the tab bar at the side.
                .clipped()
                .onAppear { show(startsWithYesterday(shown: shown) ? today : selected, in: row) }
                .onChange(of: selected) { show(selected, in: row) }
                .onChange(of: today) { show(selected, in: row) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(height: Self.height - 2, alignment: .bottom)
        }
        .frame(height: Self.height)
        // On an iPad, a window that doesn't fill the screen has its buttons in this corner.
        .containerCornerOffset(.leading, sizeToFit: true)
    }

    /// 8 days, or more in a window so wide that they would be far apart.
    static func shown(width: CGFloat) -> Int { max(8, Int(width / 110)) }

    /// The selected day is among those that show when the row starts at yesterday.
    private func startsWithYesterday(shown: Int) -> Bool {
        PickerDays.all(today: today).dropFirst().prefix(shown).contains(selected)
    }

    /// Scrolls only as far as it takes to show the day, so tapping a day never moves the row. At today,
    /// the row starts at yesterday.
    private func show(_ day: Date, in row: ScrollViewProxy) {
        if day == today, let yesterday = Schedule.calendar.date(byAdding: .day, value: -1, to: today) {
            row.scrollTo(yesterday, anchor: .leading)
        } else {
            row.scrollTo(day)
        }
    }

    private func button(_ day: Date, compact: Bool) -> some View {
        let isSelected = day == selected, enabled = available?.contains(day) == true
        let circle: CGFloat = compact ? 32 : 36
        return Button { pick(day) } label: {
            VStack(spacing: compact ? 3 : 4) {
                Text(Self.letter.string(from: day))
                    .font(.system(size: compact ? 11 : 12, weight: .semibold))
                    .frame(height: compact ? 14 : 16)
                Text(Self.number.string(from: day))
                    .font(.system(size: compact ? 17 : 19, weight: isSelected ? .semibold : .regular))
                    .opacity(isSelected && loading ? 0.4 : 1)
                    .frame(width: circle, height: circle)
                    .background { if isSelected { Circle().fill(Palette.control) } }
            }
            .foregroundStyle(enabled || isSelected ? Palette.primary : Self.gray)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(DayButtonStyle())
        .disabled(!enabled)
        .accessibilityLabel(Self.fullDate.string(from: day))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter(); f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US"); f.dateFormat = format; return f
    }
    private static let letter = formatter("EEEEE"), number = formatter("d"), fullDate = formatter("EEEE, MMMM d")
}

/// Unlike the plain style, it doesn't dim a disabled day's gray any further.
private struct DayButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.5 : 1) }
}
