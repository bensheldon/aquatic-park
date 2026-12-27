import SwiftUI

/// A line on the watch app's second page: "Water 58.6°F".
struct WatchRow: Equatable {
    var label: String
    /// Nil where the data doesn't cover the time.
    var value: String?
    /// The status color, on a circle before the value, or on the symbol if there is one.
    var dot: Color?
    var symbol: String?
}

extension Glance {
    /// The watch app's second page. Temperatures still `ahead` say "Forecast", as on the iPhone.
    func watchRows(ahead: Bool, fahrenheit: Bool) -> [WatchRow] {
        let forecast = ahead ? "Forecast " : ""
        var rows = [WatchRow(label: "Water", value: waterTempF.map { forecast + Temperature.degrees($0, digits: 1, fahrenheit: fahrenheit) })]
        // A beach warning takes the place of the last sample, which may have passed.
        if let warning { rows.append(WatchRow(label: "Beach", value: beach.shortText(), dot: qualityColor, symbol: warning.symbol)) }
        else { rows.append(WatchRow(label: "Quality", value: qualityText, dot: qualityColor, symbol: QualitySymbol.water)) }
        rows.append(WatchRow(label: "Air", value: airTempF.map { forecast + Temperature.degrees($0, fahrenheit: fahrenheit) }))
        rows.append(WatchRow(label: "Wind", value: windKt.map { kt in ["\(kt) kt", windFrom, windArrow].compactMap { $0 }.joined(separator: " ") }))
        // Left out where there's no forecast for the time, as in the iPhone app.
        if let aqi { rows.append(WatchRow(label: "AQI", value: "\(aqi)", dot: aqiColor, symbol: QualitySymbol.air)) }
        return rows
    }
}
