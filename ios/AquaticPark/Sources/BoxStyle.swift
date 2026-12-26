import SwiftUI

/// The rounded boxes on every tab: one color, corner radius and padding.
enum BoxStyle {
    static let color = Color(uiColor: uiColor)
    static let uiColor = UIColor(red: 0x1C / 255.0, green: 0x1C / 255.0, blue: 0x1E / 255.0, alpha: 1)
    static let radius: CGFloat = 20
    /// From a box's side to its text. Charts and dials run from side to side instead.
    static let padding: CGFloat = 12
    /// Between two boxes.
    static let gap: CGFloat = 8
    /// From the screen's side to a box.
    static let margin: CGFloat = 16

    /// A box can be drawn in two parts that meet, behind two views: its top and its bottom.
    enum Part { case whole, top, bottom }

    static func shape(_ part: Part = .whole) -> UnevenRoundedRectangle {
        let top = part == .bottom ? 0 : radius, bottom = part == .top ? 0 : radius
        return UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top)
    }
}

/// What's outside a box's rounded corners. Drawn in black over a chart, so the chart ends at the box's
/// corners. Clipping the chart instead would also cut the time labels under the box, and would redraw a
/// mask on every scroll frame.
struct BoxCorners: Shape {
    var part = BoxStyle.Part.whole
    func path(in rect: CGRect) -> Path { Path(rect).subtracting(BoxStyle.shape(part).path(in: rect)) }
}

extension View {
    /// Draws a box behind this view without moving or resizing it. `top` and `bottom` are how far the box
    /// reaches past the view (negative: how far inside it ends). `coversCorners` is for a chart or dial
    /// that would show outside the box's rounded corners.
    func box(_ part: BoxStyle.Part = .whole, top: CGFloat = 0, bottom: CGFloat = 0, coversCorners: Bool = false) -> some View {
        background { BoxStyle.shape(part).fill(BoxStyle.color).padding(.top, -top).padding(.bottom, -bottom) }
            .overlay {
                if coversCorners {
                    BoxCorners(part: part).fill(.black).padding(.top, -top).padding(.bottom, -bottom).allowsHitTesting(false)
                }
            }
    }
}
