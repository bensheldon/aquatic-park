import SwiftUI

struct ScheduleArrow: View {
    let state: ScheduleConditions
    let size: CGFloat
    var body: some View {
        Image(uiImage: WavyArrow.image(direction: state.direction, color: UIColor(state.color), size: size, tilt: state.tilt, length: state.length))
            .accessibilityHidden(true)
    }
}
