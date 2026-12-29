import Foundation

/// Which water quality sample counts at a time.
enum QualityBand {
    /// The one sample to show, with who took it.
    enum Shown: Equatable { case city(CitySample), surfrider(SurfriderSample) }

    /// The newer of the city's and Surfrider's samples at `time` or, from the same day, the one with
    /// the higher result, so a failing result is never hidden. The city's shows when they're equal, or
    /// when Surfrider's is stale. The Portal has the same rule, in `Wording.showsSurfrider`.
    static func shown(city samples: [CitySample], surfrider: SurfriderSample?, at time: Date) -> Shown? {
        let city = sample(samples, at: time)
        guard let surfrider, let value = surfrider.value, let date = surfrider.date,
              sample([CitySample(value: "", date: date, over: surfrider.over)], at: time) != nil else { return city.map(Shown.city) }
        guard let city else { return .surfrider(surfrider) }
        // Dates are yyyy-MM-dd, so they compare as text.
        let day = date.prefix(10), cityDay = city.date.prefix(10)
        let higher = day == cityDay && !surfrider.stale && value > count(city.value)
        return day > cityDay || higher ? .surfrider(surfrider) : .city(city)
    }

    /// The number in the city's text: 10 for "<10", 24196 for ">24196".
    private static func count(_ value: String) -> Double {
        Double(value.filter { "0123456789.".contains($0) }) ?? 0
    }

    /// The newest sample taken on or before `time` (its sample day has started in San Francisco).
    static func sample(_ samples: [CitySample], at time: Date) -> CitySample? {
        let f = DateFormatter()
        f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return samples.filter { s in f.date(from: String(s.date.prefix(10))).map { $0 <= time } ?? false }.max { $0.date < $1.date }
    }
}
