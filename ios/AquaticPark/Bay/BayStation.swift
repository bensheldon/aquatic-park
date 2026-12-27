import Foundation

/// A NOAA current station in SF Bay: either a prediction station (most of them) or one of the
/// PORTS real-time current meters.
struct BayStation: Identifiable, Equatable {
    var id: String
    var name: String
    var lat: Double
    var lon: Double
    var bin: String?
    var live: Bool
}
