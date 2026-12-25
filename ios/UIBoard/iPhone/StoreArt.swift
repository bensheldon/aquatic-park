import MapKit
import SwiftUI

/// What the App Store's screenshots show for the webcam and the Bay map.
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

    /// A picture from the webcam. `FixedClock.webcam` and its sample's water temperature match what's printed on it.
    static var webcam: Data { try! Data(contentsOf: Bundle.main.url(forResource: "webcam", withExtension: "jpg")!) }
}
