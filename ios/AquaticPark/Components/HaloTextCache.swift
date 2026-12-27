import SwiftUI

/// Labels with a dark ring, rendered once and reused (see `GraphicsContext.haloText`).
@MainActor enum HaloTextCache {
    private static var images: [String: UIImage] = [:]
    /// The ring's reach: the image is this much bigger than the text on every side, so a label lands
    /// where it did when the text itself was drawn at the point.
    static let pad: CGFloat = 1.2

    static func image(_ s: String, color: Color, size: CGFloat, weight: Font.Weight) -> UIImage {
        let key = "\(s)|\(size)|\(weight)|\(color.description)"
        if let cached = images[key] { return cached }
        let uiWeight: UIFont.Weight = switch weight {
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        default: .regular
        }
        let font = UIFont.systemFont(ofSize: size, weight: uiWeight)
        let text = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: UIColor(color)])
        let dark = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: BoxStyle.uiColor.withAlphaComponent(0.75)])
        let textSize = text.size()
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        let img = UIGraphicsImageRenderer(size: CGSize(width: ceil(textSize.width) + 2 * pad, height: ceil(textSize.height) + 2 * pad),
                                          format: format).image { _ in
            for (dx, dy) in [(-pad, -pad), (pad, pad), (-pad, pad), (pad, -pad)] {
                dark.draw(at: CGPoint(x: pad + dx, y: pad + dy))
            }
            text.draw(at: CGPoint(x: pad, y: pad))
        }
        // Labels change with the data (times, speeds), so keep the cache from growing without bound.
        if images.count > 500 { images.removeAll() }
        images[key] = img
        return img
    }
}
