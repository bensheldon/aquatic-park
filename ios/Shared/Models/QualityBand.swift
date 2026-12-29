import Foundation

/// Which water quality sample counts at a time.
enum QualityBand {
    /// The one sample to show, with who took it.
    enum Shown: Equatable { case city(CitySample), surfrider(SurfriderSample) }

    /// What a result means. Only `passed` can be called good, and only while the city says the beach is
    /// safe. `caution` is Surfrider's level under the limit; `stale` is too old for a verdict.
    enum Verdict { case passed, caution, poor, stale }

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

extension QualityBand.Shown {
    /// As its source gives it, such as "31" or "<10".
    var value: String {
        switch self { case .city(let s): s.value; case .surfrider(let s): String(Int((s.value ?? 0).rounded())) }
    }

    /// yyyy-MM-dd
    var date: String {
        switch self { case .city(let s): s.date; case .surfrider(let s): s.date ?? "" }
    }

    var source: String {
        switch self { case .city: "SFPUC"; case .surfrider: "Surfrider" }
    }

    var verdict: QualityBand.Verdict {
        switch self {
        case .city(let s): s.over ? .poor : .passed
        case .surfrider(let s): s.stale ? .stale : s.over ? .poor : s.caution ? .caution : .passed
        }
    }
}
