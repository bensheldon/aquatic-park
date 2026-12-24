import UIKit

/// The wave drawn in the tab bar icons: the water line in the Water circle and the shaft of the
/// Current arrow. One definition, so both icons draw the same wave.
enum IconWave {
    static let lineWidth: CGFloat = 1.8
    /// Crest height, for an icon `size` points square.
    static func amplitude(size: CGFloat) -> CGFloat { (size - 3) * 0.03 }
    /// Length of one wave: the circle's water line holds 3.5 of them.
    static func wavelength(size: CGFloat) -> CGFloat {
        let r = (size - 3) / 2, drop = r - (size - 3) * 0.33
        return 2 * sqrt(r * r - drop * drop) / 3.5
    }
    /// Height above or below the midline at `distance` along the wave, starting at a crest.
    static func offset(_ distance: CGFloat, size: CGFloat) -> CGFloat {
        amplitude(size: size) * cos(distance / wavelength(size: size) * 2 * .pi)
    }
}

/// The Current tab's wavy arrow, drawn for the tab bar, the header, the widgets and the watch.
enum WavyArrow {
    /// Draws into a clear square image. watchOS has no `UIGraphicsImageRenderer`.
    private static func draw(size: CGFloat, _ body: (CGContext) -> Void) -> UIImage {
        #if os(watchOS)
        UIGraphicsBeginImageContextWithOptions(CGSize(width: size, height: size), false, 0)
        defer { UIGraphicsEndImageContext() }
        guard let cg = UIGraphicsGetCurrentContext() else { return UIImage() }
        body(cg)
        return UIGraphicsGetImageFromCurrentImageContext() ?? UIImage()
        #else
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { body($0.cgContext) }
        #endif
    }

    /// `length`: the shaft's share of its full length (see `CurrentTilt.length`).
    static func image(direction: Int, color: UIColor, size: CGFloat = 25, tilt: Double = 0, length: Double = 1) -> UIImage {
        let img = draw(size: size) { cg in
            // y points down, so a head-up tilt turns a right-pointing arrow counterclockwise.
            cg.translateBy(x: size / 2, y: size / 2)
            cg.rotate(by: -CGFloat(direction) * CGFloat(tilt) * .pi / 180)
            cg.translateBy(x: -size / 2, y: -size / 2)
            let midY = size / 2, inset = size * 0.08
            let headLength = direction == 0 ? 0 : size * 0.26, headHalf = size * 0.18
            // A shorter shaft is cut from the tail end, and the arrow shifts to stay centered.
            let cut = direction == 0 ? 0 : (size - 2 * inset - headLength) * (1 - CGFloat(length))
            cg.translateBy(x: -CGFloat(direction) * cut / 2, y: 0)
            // The shaft runs from the tail to just inside the head's base.
            let tail = (direction < 0 ? size - inset : inset) + CGFloat(direction) * cut
            let base = direction < 0 ? inset + headLength : size - inset - headLength
            let from = min(tail, base), to = max(tail, base)
            // The same wave as the Water icon's water line (see IconWave), starting at the tail.
            let shaft = UIBezierPath()
            func y(_ x: CGFloat) -> CGFloat { midY + IconWave.offset(abs(x - tail), size: size) }
            var x = from
            shaft.move(to: CGPoint(x: x, y: y(x)))
            while x <= to {
                shaft.addLine(to: CGPoint(x: x, y: y(x)))
                x += 0.25
            }
            shaft.lineWidth = IconWave.lineWidth
            shaft.lineCapStyle = .round
            shaft.lineJoinStyle = .round
            color.setStroke()
            shaft.stroke()
            if direction != 0 {
                // Filled triangle head, corners slightly rounded.
                let tipX = direction > 0 ? size - inset : inset
                let backX = tipX - CGFloat(direction) * headLength
                let head = UIBezierPath()
                head.move(to: CGPoint(x: tipX, y: midY))
                head.addLine(to: CGPoint(x: backX, y: midY - headHalf))
                head.addLine(to: CGPoint(x: backX, y: midY + headHalf))
                head.close()
                head.lineWidth = size * 0.04
                head.lineJoinStyle = .round
                color.setFill()
                head.fill()
                head.stroke()
            }
        }
        return img.withRenderingMode(.alwaysOriginal)
    }
}
