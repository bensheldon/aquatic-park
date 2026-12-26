import Foundation

/// Which of the city's water quality samples counts at a time.
enum QualityBand {
    /// The newest sample taken on or before `time` (its sample day has started in San Francisco).
    static func sample(_ samples: [CitySample], at time: Date) -> CitySample? {
        let f = DateFormatter()
        f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return samples.filter { s in f.date(from: String(s.date.prefix(10))).map { $0 <= time } ?? false }.max { $0.date < $1.date }
    }
}
