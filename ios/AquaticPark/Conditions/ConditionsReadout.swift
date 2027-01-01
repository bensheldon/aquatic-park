import SwiftUI

/// The water and weather values at the selected time, one per line.
struct ConditionsReadout: View {
    let store: DashboardStore
    let time: Date
    let now: Date
    let fahrenheit: Bool
    /// The weather and the water beside each other, in a wide window.
    var columns = false
    var size: CGFloat = 15
    var spacing: CGFloat = 5

    var body: some View {
        Group {
            if columns {
                HStack(alignment: .top, spacing: 36) {
                    // VoiceOver reads one column, then the other.
                    VStack(alignment: .leading, spacing: spacing) { weather }.accessibilityElement(children: .contain)
                    VStack(alignment: .leading, spacing: spacing) { water }.accessibilityElement(children: .contain)
                }
            } else {
                VStack(alignment: .leading, spacing: spacing) {
                    weather
                    water
                }
            }
        }
        .font(.system(size: size))
    }

    @ViewBuilder private var weather: some View {
        let hour = store.hours.last(where: { $0.t <= time })
        // Left out where the data doesn't reach, so "Forecast" is never said of a time with no forecast.
        let air = Temperature.at(time, in: store.tempF)
        let ahead = Scrub.isAhead(time, now: now)
        let rain = store.rainPct.isEmpty ? nil : Parsers.interp(store.rainPct, at: time)
        let wind = store.windMph.isEmpty ? nil : Parsers.knots(Parsers.interp(store.windMph, at: time))
        // NWS gives the direction the wind blows FROM.
        let dir = hour?.wind.split(separator: " ").first.map(String.init) ?? ""
        let aqi = airQuality(time)
        Group {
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
                let gust = WindGust.knots(store.gustMph, wind: store.windMph, at: time)
                HStack(spacing: 4) {
                    Text("Wind").foregroundStyle(Palette.secondary)
                    Spacer()
                    // "5 kt NNW ↘": the speed, where it comes from, and an arrow for where it blows.
                    Text("\(wind) kt \(dir)".trimmingCharacters(in: .whitespaces)).fontWeight(.semibold).monospacedDigit()
                    if let from = Parsers.compassDegrees(dir) {
                        Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).rotationEffect(.degrees(from + 180))
                    }
                    if let gust { Text("· gusts \(gust) kt").fontWeight(.semibold).monospacedDigit() }
                }
                .lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(Palette.wind)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Wind from \(dir) at \(wind) knots" + (gust.map { ", gusts \($0) knots" } ?? ""))
            }
            if let advisory = SmallCraftAdvisory.shown(store.advisories, at: time) {
                // One line, a little smaller where it doesn't fit, such as beside the current on an open iPhone Duo.
                row(SmallCraftAdvisory.name, Text(advisory.rowText(at: time)), Palette.amber)
                    .lineLimit(1).minimumScaleFactor(0.8).accessibilityElement(children: .combine)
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
        }
    }

    @ViewBuilder private var water: some View {
        if let water = Temperature.at(time, in: store.waterTempHistory, grace: 3 * 3600) {
            row("Water temperature", Text(Temperature.text(water, digits: 1, fahrenheit: fahrenheit, ahead: Scrub.isAhead(time, now: now))), Palette.waterTemp)
                .padding(.top, columns ? 0 : 10)
        }
        qualityRows
    }

    /// The water quality sample to show at the selected time (see `QualityBand.shown`), and how old it
    /// was then.
    @ViewBuilder private var qualityRows: some View {
        let beach = BeachStatus(status: store.cityStatus, date: store.cityStatusDate, at: time, now: now), warning = beach.warning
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
        if let sample = QualityBand.shown(city: store.citySamples.isEmpty ? store.citySample.map { [$0] } ?? [] : store.citySamples, surfrider: store.surfrider, at: time) {
            sampleRow(sample.source, value: sample.value, date: sample.date, color: sample.color(safe: beach.safe), first: true, icon: warning == nil)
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
