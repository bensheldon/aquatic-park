# frozen_string_literal: true

# The API's v1/days/YYYY-MM-DD.json: the forecasts for one day in San Francisco, so the app can
# fetch only the days that have schedules or that the charts scroll to. Each list runs from 12 hours before the day to 12 hours
# after it, so the app can tell what comes next (the next slack or tide) at any time in the day.
# The sections have the same shapes as in v1/latest.json. A list is empty where its source has no
# data that far ahead: the current and tide reach about a week ahead, the weather about 7 days, the
# air quality about 5 and the water temperature 2. Past where NOAA's 30-minute current curve
# ends (about 9 days), the curve is drawn from the slack and peak times, which reach 90 days.
class DayPayload
  ZONE = "America/Los_Angeles"
  # The days published: today in San Francisco and the next 89.
  DAYS = 90
  PAD = 12.hours

  def self.dates(now = Time.current)
    today = now.in_time_zone(ZONE).to_date
    (0...DAYS).map { today + _1 }
  end

  def self.build(date, series: nil, summary: nil)
    summary ||= Sources.summary
    day = Time.find_zone!(ZONE).local(date.year, date.month, date.day)
    from, to = day - PAD, day + 1.day + PAD
    series ||= cached_series(summary["fetchedAt"])
    { "version" => 1, "generatedAt" => Time.current.utc.iso8601, "fetchedAt" => summary["fetchedAt"],
      "date" => date.iso8601, "timeZone" => ZONE }.merge(new(series, from, to).sections)
  end

  # All 90 days are built from one read of the stored points, not 90.
  def self.cached_series(fetched_at)
    @cached = nil unless @cached&.first == fetched_at
    @cached ||= [fetched_at, Sources.read_all(from: Time.current - 2.days)]
    @cached.last
  end

  # A curve every 30 minutes between the current's events: slack is 0 kt, a peak is its speed,
  # and between them the speed follows half a cosine, as the predictions do.
  def self.curve_from_events(events)
    events.each_cons(2).flat_map do |a, b|
      t0, t1 = Time.parse(a["t"]), Time.parse(b["t"])
      start = Time.at((t0.to_i / 1800.0).ceil * 1800).utc
      (start.to_i...t1.to_i).step(1800).map do |s|
        f = (s - t0.to_i).to_f / (t1 - t0)
        { "t" => Time.at(s).utc.iso8601, "v" => (a["v"] + (b["v"] - a["v"]) * (1 - Math.cos(Math::PI * f)) / 2).round(2) }
      end
    end
  end

  def initialize(series, from, to)
    @series, @from, @to = series, from.utc.iso8601, to.utc.iso8601
  end

  def sections
    { "tide" => { "hilo" => points("noaa-tide-hilo", "hilo", "type", "v") },
      "current" => { "curve" => curve, "events" => points("noaa-current-events", "events", "type", "v") },
      "waterTemp" => { "history" => points("noaa-sfbofs-water-temp", "temperatureF", "v") },
      "weather" => { "hourly" => points("nws-hourly", "hourly", "temp", "windDir", "windMph", "sky"),
                     "temperatureF" => points("nws-grid", "temperatureF", "v"),
                     "rainChance" => points("nws-grid", "rainChance", "v"),
                     "windMph" => points("nws-grid", "windMph", "v"),
                     "windGustMph" => points("nws-grid", "windGustMph", "v"),
                     "skyCover" => points("nws-grid", "skyCover", "v"),
                     "airQuality" => points("open-meteo-air-quality", "usAqi", "v") } }
  end

  private

  # NOAA's curve where it reaches; after it ends, one drawn from the events.
  def curve
    measured = points("noaa-current-curve", "curve", "v")
    last = Array(@series.dig("noaa-current-curve", "curve")).map { _1["t"] }.max || ""
    events = Array(@series.dig("noaa-current-events", "events")).select { _1["t"] >= @from[0, 10] && _1["t"] < (Time.parse(@to) + 1.day).utc.iso8601 }
    drawn = self.class.curve_from_events(events.sort_by { _1["t"] }).select { |p| p["t"] > last && p["t"] >= @from && p["t"] < @to }
    measured + drawn
  end

  # The points in the day and its padding, without the storage fields; empty without data.
  def points(source, key, *fields)
    Array(@series.dig(source, key)).select { |p| p["t"] >= @from && p["t"] < @to }.map { |p| p.slice("t", *fields) }
  end
end
