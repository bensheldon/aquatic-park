import SwiftUI

struct SectionLabel: View {
    let text: String
    var color: Color = Palette.secondary
    init(_ text: String, color: Color = Palette.secondary) { self.text = text; self.color = color }
    var body: some View {
        Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(color)
    }
}
