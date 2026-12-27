import SwiftUI

/// "Now", or the time the crown is at in amber. Tapping it goes back to now.
struct TimeLabel: View {
    @Binding var scrub: CrownScrub
    let time: Date
    let now: Date
    var short = false

    var body: some View {
        Group {
            if scrub.traveling {
                Button { scrub.backToNow() } label: {
                    HStack(spacing: 4) {
                        // Hidden from VoiceOver, which would read the symbol's own name, and that differs by direction.
                        Image(systemName: BackToNow.symbol(showing: time, now: now)).accessibilityHidden(true)
                        Text(Self.day.string(from: time) + " " + WatchTimes.text(time, short: short))
                    }
                }
                .buttonStyle(.plain).foregroundStyle(Palette.travel)
                .accessibilityHint("Back to now")
            } else {
                Text("Now").foregroundStyle(Palette.secondary)
            }
        }
        .font(.system(size: 15, weight: .medium))
    }

    private static let day: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = sfTimeZone; f.dateFormat = "EEE"; return f
    }()
}
