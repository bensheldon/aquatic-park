import SwiftUI

/// "Unsafe · today" after the water quality's icon, or "Closed · today" after a warning triangle.
/// The word makes it read as a warning without color.
struct WarningLabel: View {
    let warning: BeachWarning
    let beach: BeachStatus
    var body: some View {
        HStack(spacing: 3) {
            WarningIcon(warning: warning, color: warning.color)
            Text(beach.shortText() ?? warning.short).foregroundStyle(Palette.primary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(beach.sentence ?? warning.sentence)
    }
}
