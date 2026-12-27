import SwiftUI

/// The water and weather values at the selected time, one per line.
struct ConditionsReadout: View {
    let store: DashboardStore
    let time: Date
    let now: Date
    let fahrenheit: Bool

    var body: some View {
        let hour = store.hours.last(where: { $0.t <= time })
        // Left out where the data doesn't reach, so "Forecast" is never said of a time with no forecast.
        let water = Temperature.at(time, in: store.waterTempHistory, grace: 3 * 3600)
        let air = Temperature.at(time, in: store.tempF)
        let ahead = Scrub.isAhead(time, now: now)
        let rain = store.rainPct.isEmpty ? nil : Parsers.interp(store.rainPct, at: time)
        let wind = store.windMph.isEmpty ? nil : Parsers.knots(Parsers.interp(store.windMph, at: time))
        // NWS gives the direction the wind blows FROM.
        let dir = hour?.wind.split(separator: " ").first.map(String.init) ?? ""
        let aqi = airQuality(time)
        return VStack(alignment: .leading, spacing: 5) {
            if let hour {
                HStack(spacing: 6) {
                    Text("Weather").foregroundStyle(Palette.secondary)
                    Spacer()
                    Image(systemName: symbol(for: hour.sky, at: time)).symbolRenderingMode(.multicolor)
                    Text(hour.sky).fontWeight(.semibold).foregroundStyle(Palette.primary)
                }
            }
            if let air { row("Air temperature", Text(Temperature.text(air, fahrenheit: fahrenheit, ahead: ahead)), Palette.tempLabel) }
            if let wind {
                HStack(spacing: 4) {
                    Text("Wind").foregroundStyle(Palette.secondary)
                    Spacer()
                    // "5 kt NNW ↘": the speed, where it comes from, and an arrow for where it blows.
                    Text("\(wind) kt \(dir)".trimmingCharacters(in: .whitespaces)).fontWeight(.semibold).monospacedDigit()
                    if let from = Parsers.compassDegrees(dir) {
                        Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).rotationEffect(.degrees(from + 180))
                    }
                }
                .foregroundStyle(Palette.wind)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Wind from \(dir) at \(wind) knots")
            }
            if let rain { row("Rain", Text("\(Int(rain.rounded()))% chance"), Palette.rainLabel) }
            if let clouds = store.skyCover.isEmpty ? nil : Parsers.interp(store.skyCover, at: time) {
                row("Cloud cover", Text("\(Int(clouds.rounded()))%"), Palette.primary)
            }
            if let aqi {
                let category = AirQualityCategory(aqi: aqi)
                row("Air quality", Text("\(QualitySymbol.image(QualitySymbol.air)) AQI \(Int(aqi.rounded())) · \(category.name)")
                    .accessibilityLabel("AQI \(Int(aqi.rounded())), \(category.name)"), Palette.aqi(category))
            }
            if let water {
                row("Water temperature", Text(Temperature.text(water, digits: 1, fahrenheit: fahrenheit, ahead: ahead)), Palette.waterTemp)
                    .padding(.top, 10)
            }
            qualityRows
        }
        .font(.system(size: 15))
    }

    /// The most recent water quality sample at the selected time, from SFPUC or Surfrider, and how
    /// old it was then.
    @ViewBuilder private var qualityRows: some View {
        let beach = BeachStatus(status: store.cityStatus, date: store.cityStatusDate, at: time, now: now), warning = beach.warning
        // A sample that passed is only green while the city says the beach is safe.
        let passed = beach.safe ? Palette.green : Palette.primary
        let city = QualityBand.sample(store.citySamples, at: time) ?? (store.citySamples.isEmpty ? store.citySample : nil)
        let surfrider: (value: Double, date: String, color: Color)? = {
            guard let s = store.surfrider, let v = s.value, let date = s.date,
                  QualityBand.sample([CitySample(value: "", date: date, over: s.over)], at: time) != nil else { return nil }
            return (v, date, s.stale ? Palette.secondary : s.over ? Palette.red : s.caution ? Palette.amber : passed)
        }()
        if let warning {
            // "Unsafe: sewage discharge", with "as of today" on the line below, like the sample's.
            HStack(alignment: .firstTextBaseline) {
                Text("Beach warning").foregroundStyle(Palette.secondary)
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text(warning.name).fontWeight(.semibold).foregroundStyle(warning.color)
                    if let asOf = BeachStatus.asOf(beach.days) { Text(asOf).font(.system(size: 13)).foregroundStyle(Palette.secondary) }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(beach.sentence ?? warning.sentence)
        }
        // Dates are yyyy-MM-dd, so they compare as text.
        if let s = surfrider, s.date.prefix(10) > (city?.date.prefix(10) ?? "") {
            sampleRow("Surfrider", value: "\(Int(s.value.rounded()))", date: s.date, color: s.color, first: true, icon: warning == nil)
        } else if let city {
            sampleRow("SFPUC", value: city.value, date: city.date, color: city.over ? Palette.red : passed, first: true, icon: warning == nil)
        }
    }

    /// `first`: only the first sample's line says "Water quality". `icon`: left out during a beach
    /// warning, whose own line comes first.
    private func sampleRow(_ label: String, value: String, date: String, color: Color, first: Bool, icon: Bool) -> some View {
        // "<10" is below what the test can measure: "under 10".
        let shown = value.hasPrefix("<") ? "under " + value.dropFirst().trimmingCharacters(in: .whitespaces) : value
        let ago = Parsers.sampledAgo(date, now: time)?.replacingOccurrences(of: "Sampled ", with: "") ?? ""
        // "Water quality    < 10 MPN", with "5d ago · SFPUC" on the line below.
        return HStack(alignment: .firstTextBaseline) {
            Text(first ? "Water quality" : "").foregroundStyle(Palette.secondary)
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                (icon ? Text("\(QualitySymbol.image(QualitySymbol.water)) \(shown) MPN") : Text("\(shown) MPN"))
                    .accessibilityLabel("\(shown) MPN").fontWeight(.semibold).monospacedDigit().foregroundStyle(color)
                Text("\(ago) · \(label)").font(.system(size: 13)).foregroundStyle(Palette.secondary)
            }
        }
    }

    private func row(_ label: String, _ value: Text, _ color: Color) -> some View {
        HStack {
            Text(label).foregroundStyle(Palette.secondary)
            Spacer()
            value.fontWeight(.semibold).monospacedDigit().foregroundStyle(color)
        }
    }

    /// The AQI at a time, if the forecast covers it.
    private func airQuality(_ t: Date) -> Double? {
        guard let first = store.airQuality.first, let last = store.airQuality.last, t >= first.t, t <= last.t else { return nil }
        return Parsers.interp(store.airQuality, at: t)
    }
}
