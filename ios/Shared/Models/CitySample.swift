import Foundation

struct CitySample: Equatable {
    /// Raw value, e.g. "31" or "<10".
    var value: String
    /// yyyy-MM-dd
    var date: String
    var over: Bool
}
