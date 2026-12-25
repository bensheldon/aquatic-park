import MapKit
import SwiftUI

/// What the App Store's screenshots show in place of the webcam's picture and Apple's map.
enum StoreArt {
    /// The land around the bay. shore.json is simplified from the US Census Bureau's 2023 county
    /// boundaries (cb_2023_us_county_500k), which are in the public domain.
    struct Land: View {
        let frame: MapFrame

        private static let shores: [[CLLocationCoordinate2D]] = {
            let url = Bundle.main.url(forResource: "shore", withExtension: "json")!
            let rings = try! JSONDecoder().decode([[[Double]]].self, from: Data(contentsOf: url))
            return rings.map { $0.map { CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) } }
        }()

        var body: some View {
            Canvas { ctx, _ in
                var land = Path()
                for shore in Self.shores { land.addLines(shore.map(frame.point)); land.closeSubpath() }
                let color = Color(red: 0.17, green: 0.18, blue: 0.20)
                ctx.fill(land, with: .color(color))
                // Covers the hairlines between counties.
                ctx.stroke(land, with: .color(color), lineWidth: 0.7)
            }
        }
    }

    /// A drawing of a cove, not a picture from the webcam, and it says so.
    static var webcam: Data {
        let size = CGSize(width: 1280, height: 720)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { ctx in
            let cg = ctx.cgContext
            func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> UIColor { UIColor(red: r, green: g, blue: b, alpha: a) }
            func shade(_ top: UIColor, _ bottom: UIColor, _ from: CGFloat, _ to: CGFloat) {
                let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [top.cgColor, bottom.cgColor] as CFArray, locations: nil)!
                cg.saveGState(); cg.clip(to: CGRect(x: 0, y: from, width: size.width, height: to - from))
                cg.drawLinearGradient(g, start: CGPoint(x: 0, y: from), end: CGPoint(x: 0, y: to), options: []); cg.restoreGState()
            }
            func hills(_ color: UIColor, base: CGFloat, _ heights: [CGFloat]) {
                let p = UIBezierPath(); p.move(to: CGPoint(x: 0, y: base))
                let step = size.width / CGFloat(heights.count - 1)
                p.addLine(to: CGPoint(x: 0, y: base - heights[0]))
                for i in 1..<heights.count {
                    let x = CGFloat(i) * step
                    p.addCurve(to: CGPoint(x: x, y: base - heights[i]), controlPoint1: CGPoint(x: x - step / 2, y: base - heights[i - 1]),
                               controlPoint2: CGPoint(x: x - step / 2, y: base - heights[i]))
                }
                p.addLine(to: CGPoint(x: size.width, y: base)); p.close(); color.setFill(); p.fill()
            }
            shade(rgb(0.42, 0.62, 0.82), rgb(0.86, 0.90, 0.92), 0, 330)
            hills(rgb(0.55, 0.65, 0.74), base: 330, [60, 95, 70, 120, 150, 95, 60, 80, 40])
            hills(rgb(0.36, 0.47, 0.50), base: 332, [20, 35, 60, 30, 12, 22, 50, 70, 45])
            shade(rgb(0.36, 0.55, 0.62), rgb(0.10, 0.27, 0.35), 330, 720)
            // Ripples, wider and further apart nearer the viewer.
            rgb(1, 1, 1, 0.13).setFill()
            for i in 0..<90 {
                let near = CGFloat(i) / 90, y = 340 + near * near * 370, w = 24 + near * 120
                let x = CGFloat((i * 397) % 1400) - 60
                UIBezierPath(roundedRect: CGRect(x: x, y: y, width: w, height: 1.5 + near * 3), cornerRadius: 2).fill()
            }
            // Buoys.
            let buoys: [(CGFloat, CGFloat, CGFloat)] = [(250, 420, 7), (520, 432, 8), (800, 446, 9), (1090, 462, 11)]
            for (x, y, r) in buoys {
                rgb(0.05, 0.15, 0.2, 0.35).setFill(); UIBezierPath(ovalIn: CGRect(x: x - r * 1.3, y: y + r * 0.6, width: r * 2.6, height: r * 0.7)).fill()
                rgb(0.95, 0.45, 0.16).setFill(); UIBezierPath(ovalIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)).fill()
            }
            NSAttributedString(string: "Drawing in place of the live webcam", attributes: [.font: UIFont.systemFont(ofSize: 34, weight: .medium), .foregroundColor: UIColor.white])
                .draw(at: CGPoint(x: 40, y: 640))
        }
    }
}
