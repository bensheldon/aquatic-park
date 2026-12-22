# frozen_string_literal: true

# The API's v1/days/YYYY-MM-DD.json: the forecasts for one day in San Francisco, so the app can
# fetch only the days that have swims. Each list runs from 12 hours before the day to 12 hours
# after it, so the app can tell what comes next (the next slack or tide) at any time in the day.
# The sections have the same shapes as in v1/latest.json. A list is empty where its source has no
# data that far ahead: the current and tide reach about a week ahead, the weather about 7 days, the
# air quality about 5 and the water temperature 2.
class DayPayload
  ZONE = "America/Los_Angeles"
  # The days published: today in San Francisco and the next 7.
  DAYS = 8
  PAD = 12.hours

  def self.dates(now = Time.current)
    today = now.in_time_zone(ZONE).to_date
    (0...DAYS).map { today + _1 }
  end

  def self.build(date, series: nil, summary: nil)
    summary ||= Sources.summary
    day = Time.find_zone!(ZONE).local(date.year, date.month, date.day)
    from, to = day - PAD, day + 1.day + PAD
    series ||= Sources.read_all(from: from)
    { "version" => 1, "generatedAt" => Time.current.utc.iso8601, "fetchedAt" => summary["fetchedAt"],
      "date" => date.iso8601, "timeZone" => ZONE }.merge(new(series, from, to).sections)
  end

  def initialize(series, from, to)
    @series, @from, @to = series, from.utc.iso8601, to.utc.iso8601
  end

  def sections
    { "tide" => { "hilo" => points("noaa-tide-hilo", "hilo", "type", "v") },
      "current" => { "curve" => points("noaa-current-curve", "curve", "v"),
                     "events" => points("noaa-current-events", "events", "type", "v") },
      "waterTemp" => { "history" => points("noaa-sfbofs-water-temp", "temperatureF", "v") },
      "weather" => { "hourly" => points("nws-hourly", "hourly", "temp", "windDir", "windMph", "sky"),
                     "temperatureF" => points("nws-grid", "temperatureF", "v"),
                     "rainChance" => points("nws-grid", "rainChance", "v"),
                     "windMph" => points("nws-grid", "windMph", "v"),
                     "skyCover" => points("nws-grid", "skyCover", "v"),
                     "airQuality" => points("open-meteo-air-quality", "usAqi", "v") } }
  end

  private

  # The points in the day and its padding, without the storage fields; empty without data.
  def points(source, key, *fields)
    Array(@series.dig(source, key)).select { |p| p["t"] >= @from && p["t"] < @to }.map { |p| p.slice("t", *fields) }
  end
end
