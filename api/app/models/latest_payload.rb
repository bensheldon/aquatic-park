# frozen_string_literal: true

# The API's v1/latest.json: what the app shows, built from the stored points (see Sources), from
# 48 hours back to the end of the forecasts. Decisions about display live here, not in storage.
# Sections that can't be built are left out and listed under "failed".
class LatestPayload
  PAST = 48.hours
  # The current and tide reach far ahead for v1/days; latest.json keeps them to 3 days, about
  # what it had before, so it stays small.
  FUTURE = 3.days
  # Water quality is sampled about weekly; the app shows the last few samples.
  QUALITY_PAST = 120.days
  QUALITY_SOURCES = %w[datasf-entero bwtf-replay bwtf-surfrider].freeze

  # `series` and `summary` default to what's stored (see Sources).
  def self.build(series: nil, summary: nil, catalog: nil)
    summary ||= Sources.summary
    catalog ||= Sources.catalog
    now = summary["fetchedAt"] ? Time.zone.parse(summary["fetchedAt"]) : Time.current
    series ||= Sources.read_all(from: now - PAST).merge(QUALITY_SOURCES.to_h { [_1, Sources.read(_1, from: now - QUALITY_PAST)] })
    sections = new(series, now).sections
    failed = sections.select { |_, v| v.is_a?(Exception) }.map { |k, v| { "feed" => k, "error" => v.message } }

    payload = { "version" => 1, "generatedAt" => Time.current.utc.iso8601, "fetchedAt" => summary["fetchedAt"],
                "location" => { "name" => "Aquatic Park, San Francisco", "lat" => 37.8065, "lon" => -122.4233,
                                "timeZone" => "America/Los_Angeles" } }
    sections.each { |k, v| payload[k] = v unless v.is_a?(Exception) }
    payload["sources"] = catalog
    payload["failed"] = failed + summary.fetch("errors", {}).map { |k, v| { "source" => k, "error" => v } }
    payload
  end

  def initialize(series, now)
    @series, @now = series, now
  end

  def sections
    {
      "tide" => -> { tide },
      "current" => -> { current },
      "waterTemp" => -> { water_temp },
      "quality" => -> { quality },
      "weather" => -> { weather },
      "marineAlerts" => -> { marine_alerts },
      "webcam" => -> { Sources::Fetch.webcam(Array(@series.dig("serc-embed", "stream")).last&.dig("youtubeId")) }
    }.transform_values { |build| build.call rescue $! }
  end

  private

  # A stored series from 48 hours back, without the storage fields.
  def points(source, key, *fields, future: nil)
    list = @series.dig(source, key) or raise "no #{source} #{key}"
    from = (@now - PAST).utc.iso8601
    to = future && (@now + future).utc.iso8601
    list.select { |p| p["t"] >= from && (to.nil? || p["t"] <= to) }.map { |p| p.slice("t", *fields) }
  end

  def tide
    { "station" => "9414305", "name" => "North Point, Pier 41", "datum" => "MLLW", "units" => "ft",
      "hilo" => points("noaa-tide-hilo", "hilo", "type", "v", future: FUTURE) }
  end

  def current
    { "station" => "SFB1204", "name" => "Alcatraz Island, southwest of", "bin" => 18, "depthFt" => 2, "units" => "kt",
      "note" => "positive = flood, negative = ebb",
      "curve" => points("noaa-current-curve", "curve", "v", future: FUTURE),
      "events" => points("noaa-current-events", "events", "type", "v", future: FUTURE) }
  end

  # NOAA's SFBOFS model at Pier 41. "latest" is the hour at or before now.
  def water_temp
    history = points("noaa-sfbofs-water-temp", "temperatureF", "v")
    latest = history.reverse.find { |p| Time.parse(p["t"]) <= @now } || history.first or raise "no water temperatures"
    run = @series.dig("noaa-sfbofs-water-temp", "temperatureF").filter_map { _1["issued"] }.max
    { "station" => "9414305", "name" => "Pier 41", "source" => "NOAA SFBOFS", "run" => run, "units" => "F",
      "latest" => latest, "history" => history }
  end

  def weather
    { "hourly" => points("nws-hourly", "hourly", "temp", "windDir", "windMph", "sky"),
      "observedF" => (points("nws-observations", "temperatureF", "v") rescue []),
      "temperatureF" => points("nws-grid", "temperatureF", "v"),
      "rainChance" => points("nws-grid", "rainChance", "v"),
      "windMph" => points("nws-grid", "windMph", "v"),
      # Left out if none are stored, without failing the section.
      "windGustMph" => (points("nws-grid", "windGustMph", "v") rescue nil),
      "skyCover" => points("nws-grid", "skyCover", "v"),
      # Modeled, from Open-Meteo; left out if that source has no data, without failing the section.
      "airQuality" => (points("open-meteo-air-quality", "usAqi", "v") rescue nil) }.compact
  end

  # An empty list means the last fetch that worked, at "checkedAt", found none. Until one has worked, the
  # section fails.
  def marine_alerts
    fetches = points(Sources::MarineAlerts::NAME, "alerts", "alerts")
    raise "no marine alerts fetched in 48 hours" if fetches.empty?
    { "zone" => Sources::MarineAlerts::ZONE, "checkedAt" => fetches.last["t"],
      "alerts" => Sources::MarineAlerts.advisories(fetches, (@now - PAST).utc.iso8601) }
  end

  # Water quality is dated samples; the newest come first, as before.
  def quality
    samples = Array(@series.dig("datasf-entero", "samples")).reverse.first(10).map { |p| { "date" => p["t"], "value" => p["value"], "over" => p["over"] } }
    status = Array(@series.dig("bwtf-replay", "status")).last&.then { |p| { "date" => p["t"], "status" => p["status"] } }
    sr = Array(@series.dig("bwtf-surfrider", "samples")).last
    surfrider = sr && { "value" => sr["value"], "date" => sr["t"], "over" => sr["over"], "caution" => sr["caution"],
                        "stale" => sr["stale"], "limit" => sr["limit"], "cautionAt" => sr["cautionAt"] }.compact
    { "beach" => Sources::Fetch::BEACH, "enteroLimit" => Sources::Fetch::ENTERO_LIMIT, "cityStatus" => status,
      "citySample" => samples.first, "citySamples" => samples, "surfrider" => surfrider }
  end
end
