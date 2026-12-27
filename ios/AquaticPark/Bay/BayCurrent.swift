import Foundation

/// A current reading for the map: signed speed for predictions (+flood/-ebb), and the compass
/// direction the water is moving toward.
struct BayCurrent: Equatable {
    var knots: Double
    /// Degrees true, the direction the water flows toward.
    var toward: Double
    var flood: Bool
}
