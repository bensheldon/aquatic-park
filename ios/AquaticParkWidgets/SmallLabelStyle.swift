import SwiftUI

/// A symbol in the label color and a value in the value color, close together.
struct SmallLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.foregroundStyle(Palette.secondary).imageScale(.small).fontWeight(.bold)
            configuration.title.foregroundStyle(Palette.primary)
        }
    }
}
