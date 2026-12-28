import SwiftUI

struct ScheduleLockScreenView: View {
    let attributes: SwimActivityAttributes
    let state: ScheduleConditions
    var stale = false
    var body: some View {
        let h = attributes.header(state, stale: stale)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                ScheduleArrow(state: state, size: 36)
                VStack(alignment: .leading, spacing: 0) {
                    // A long name wraps to a second line rather than being cut off.
                    Text(attributes.label.isEmpty ? Schedule.defaultName : attributes.label).font(.headline).foregroundStyle(Palette.primary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    // "Starts 11:00 pm" when the time on the right is the conditions' time.
                    if let sub = h.subtitle {
                        Text(sub).font(.subheadline).foregroundStyle(Palette.secondary)
                    }
                }
                Spacer(minLength: 4)
                HeaderTime(header: h, font: .title2.weight(.semibold)).fixedSize()
            }
            ScheduleConditionsView(state: state, ahead: h.ahead)
        }
        .padding(16)
    }
}
