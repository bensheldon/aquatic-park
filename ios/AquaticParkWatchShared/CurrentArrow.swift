import SwiftUI
import WidgetKit

/// The current's wavy arrow, as on the iPhone. A tinted face colors it.
struct CurrentArrow: View {
    let glance: Glance
    let size: CGFloat
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let full = renderingMode == .fullColor
        let img = WavyArrow.image(direction: glance.direction, color: UIColor(full ? glance.currentColor : .white),
                                  size: size, tilt: glance.tilt, length: glance.length)
        Image(uiImage: full ? img : img.withRenderingMode(.alwaysTemplate)).widgetAccentable().accessibilityHidden(true)
    }
}
