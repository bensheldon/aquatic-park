import MapKit
import SwiftUI

// These stand in for MapKit's, so the Bay map has a plain background instead of Apple's map, which
// loads over the network and never draws exactly the same twice. The app's own arrows go on top.

/// A plain sea, with the annotations where the real map puts them, or very nearly.
struct Map<Content: View>: View {
    @Binding private var position: MapCameraPosition
    private let content: Content

    init(position: Binding<MapCameraPosition>, @ViewBuilder content: () -> Content) {
        _position = position
        self.content = content()
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(red: 0.07, green: 0.13, blue: 0.27)
                if let region = position.region, Studio.store { StoreArt.Land(frame: MapFrame(region: region, size: geo.size)) }
                if let region = position.region { content.environment(\.mapFrame, MapFrame(region: region, size: geo.size)) }
            }
        }
        .clipped()
    }
}

/// Where coordinates go in a map that fits the whole region, north up.
struct MapFrame {
    var region = MKCoordinateRegion(), size = CGSize.zero

    func point(_ c: CLLocationCoordinate2D) -> CGPoint {
        let center = MKMapPoint(region.center), p = MKMapPoint(c), half = region.span
        let top = MKMapPoint(CLLocationCoordinate2D(latitude: region.center.latitude + half.latitudeDelta / 2, longitude: region.center.longitude - half.longitudeDelta / 2))
        let bottom = MKMapPoint(CLLocationCoordinate2D(latitude: region.center.latitude - half.latitudeDelta / 2, longitude: region.center.longitude + half.longitudeDelta / 2))
        let scale = min(size.width / (bottom.x - top.x), size.height / (bottom.y - top.y))
        return CGPoint(x: size.width / 2 + (p.x - center.x) * scale, y: size.height / 2 + (p.y - center.y) * scale)
    }
}

private struct MapFrameKey: EnvironmentKey { static let defaultValue = MapFrame() }

extension EnvironmentValues {
    var mapFrame: MapFrame {
        get { self[MapFrameKey.self] }
        set { self[MapFrameKey.self] = newValue }
    }
}

struct Annotation<Content: View>: View {
    @Environment(\.mapFrame) private var frame
    private let coordinate: CLLocationCoordinate2D, content: Content

    init(_ title: String, coordinate: CLLocationCoordinate2D, anchor: UnitPoint, @ViewBuilder content: () -> Content) {
        self.coordinate = coordinate
        self.content = content()
    }

    var body: some View { content.position(frame.point(coordinate)) }
}

extension View {
    func annotationTitles(_ visibility: Visibility) -> some View { self }
}
