import SwiftUI

/// The time on the right, with "Scheduled", "Now" or "As of" above it.
struct HeaderTime: View {
    let header: SchedulePlanner.Header
    let font: Font
    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            if let caption = header.caption { Text(caption).font(.caption).foregroundStyle(Palette.secondary) }
            Text(header.time).font(font).foregroundStyle(Palette.primary)
        }
    }
}
