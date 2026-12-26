import Foundation

struct HourForecast: Equatable {
    var t: Date
    var temp: Int
    /// The direction and speed in knots, e.g. "WNW 13".
    var wind: String
    var sky: String
}
