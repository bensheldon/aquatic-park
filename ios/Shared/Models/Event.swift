import Foundation

struct Event: Equatable {
    var t: Date
    /// Tides: "H" / "L". Currents: "flood" / "ebb" / "slack".
    var type: String
    var v: Double
}
