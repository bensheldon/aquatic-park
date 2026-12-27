import SwiftUI

/// An arrow pointing where the water flows, length by speed, with the speed under it.
struct CurrentArrow: View {
    let current: BayCurrent
    let live: Bool
    var selected = false

    var body: some View {
        let color = live ? Color.white : (current.flood ? Palette.flood : Palette.ebb)
        let length = 14 + min(current.knots, 4) * 9
        VStack(spacing: 1) {
            ZStack {
                if live { Circle().stroke(Color.white, lineWidth: 2).frame(width: 34, height: 34) }
                if selected { Circle().fill(Palette.travel.opacity(0.2)).stroke(Palette.travel, lineWidth: 1.5).frame(width: 28, height: 28) }
                Image(systemName: "arrow.up")
                    .resizable().scaledToFit()
                    .frame(width: length * 0.55, height: length)
                    .fontWeight(.heavy)
                    .foregroundStyle(color)
                    .rotationEffect(.degrees(current.toward))
                    .shadow(color: .black.opacity(0.7), radius: 1.5)
            }
            // Speeds only on live meters; predicted arrows say it with their length.
            if live {
                Text(String(format: "%.1f kt", current.knots))
                    .font(.system(size: 10, weight: .bold)).monospacedDigit()
                    .foregroundStyle(color)
                    .shadow(color: .black, radius: 2)
            }
        }
        .opacity(current.knots < 0.15 ? 0.5 : 1)
    }
}
