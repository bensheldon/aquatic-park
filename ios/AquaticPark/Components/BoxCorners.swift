import SwiftUI

/// What's outside a box's rounded corners. Drawn in black over a chart, so the chart ends at the box's
/// corners. Clipping the chart instead would also cut the time labels under the box, and would redraw a
/// mask on every scroll frame.
struct BoxCorners: Shape {
    var part = BoxStyle.Part.whole
    func path(in rect: CGRect) -> Path { Path(rect).subtracting(BoxStyle.shape(part).path(in: rect)) }
}
