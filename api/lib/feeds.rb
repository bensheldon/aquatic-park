# frozen_string_literal: true

require "json"
require "net/http"
require "time"
require "uri"

# Fetches and normalizes every third-party feed the app uses. Stdlib only.
# All times are ISO-8601 UTC strings; NOAA is queried with time_zone=gmt.
module Feeds
  USER_AGENT = "AquaticParkSwim/1.0 (github.com aquatic-park)"
  NOAA = "https://api.tidesandcurrents.noaa.gov/api/prod/datagetter"
  NWS_POINT = "https://api.weather.gov/gridpoints/MTR/85,107"
  NWS_OBS = "https://api.weather.gov/stations/SFOC1/observations?limit=100"
  BWTF = "https://bwtf-sf.vercel.app/api/today/"
  DATASF = "https://data.sf.gov/resource/v3fv-x3ux.json?source=BAY%23211_SL&analyte=ENTERO&$order=sample_date%20DESC&$limit=5"
  STREAM_LOOKUP = "https://serc-live-webcam.ps-07f.workers.dev/embed"
  BEACH = "BAY#211_SL"
  ENTERO_LIMIT = 104
  WATER_TEMP_STATIONS = [%w[9414290 Golden\ Gate], %w[9414750 Alameda]].freeze
  FALLBACK_STREAM = "pIcWHvl_1SE"

  module_function

  def get(url, accept: "application/geo+json, application/json")
    uri = URI(url)
    req = Net::HTTP::Get.new(uri)
    req["User-Agent"] = USER_AGENT
    req["Accept"] = accept
    res = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 15, read_timeout: 30) { |h| h.request(req) }
    raise "#{res.code} from #{uri.host}" unless res.is_a?(Net::HTTPSuccess)
    res.body
  end

  def get_json(url) = JSON.parse(get(url))

  def iso(time) = time.utc.iso8601

  # "2026-12-13 15:31" in GMT -> ISO
  def noaa_time(s) = iso(Time.strptime("#{s} UTC", "%Y-%m-%d %H:%M %Z"))

  def noaa(query)
    get_json("#{NOAA}?#{query}&units=english&time_zone=gmt&format=json&application=aquatic_park")
  end

  def begin_date(now, hours_back) = (now - hours_back * 3600).utc.strftime("%Y%m%d %H:00").sub(" ", "%20")

  # --- NOAA ---

  # Highs and lows at North Point, Pier 41 (subordinate station: no 6-minute curve).
  def tide(now)
    d = noaa("station=9414305&product=predictions&datum=MLLW&interval=hilo&begin_date=#{begin_date(now, 36)}&range=120")
    { "station" => "9414305", "name" => "North Point, Pier 41", "datum" => "MLLW", "units" => "ft",
      "hilo" => d.fetch("predictions").map { |p| { "t" => noaa_time(p["t"]), "type" => p["type"], "v" => p["v"].to_f } } }
  end

  # Pier 35 current predictions: a 30-minute curve plus max flood/ebb and slack events.
  def current(now)
    q = "station=SFB1205&bin=15&product=currents_predictions&begin_date=#{begin_date(now, 24)}&range=86"
    curve = noaa("#{q}&interval=30").dig("current_predictions", "cp")
    events = noaa("#{q}&interval=max_slack").dig("current_predictions", "cp")
    { "station" => "SFB1205", "name" => "North Point, Pier 35", "bin" => 15, "depthFt" => 12, "units" => "kt",
      "note" => "positive = flood, negative = ebb",
      "curve" => curve.map { |p| { "t" => noaa_time(p["Time"]), "v" => p["Velocity_Major"].to_f } },
      "events" => events.map { |p| { "t" => noaa_time(p["Time"]), "type" => p["Type"], "v" => p["Velocity_Major"].to_f } } }
  end

  # First station with a reading in the last 3 h, and its last 48 h of 6-minute readings.
  def water_temp(now)
    WATER_TEMP_STATIONS.each do |id, name|
      d = noaa("station=#{id}&product=water_temperature&begin_date=#{begin_date(now, 48)}&range=50") rescue next
      readings = (d["data"] || []).filter_map { |p| { "t" => noaa_time(p["t"]), "v" => p["v"].to_f } unless p["v"].to_s.empty? }
      last = readings.last
      next unless last && now - Time.parse(last["t"]) < 3 * 3600
      return { "station" => id, "name" => name, "units" => "F", "latest" => last, "history" => readings }
    end
    raise "no water temperature station has a recent reading"
  end

  # --- NWS ---

  def hourly
    periods = get_json("#{NWS_POINT}/forecast/hourly").dig("properties", "periods")
    periods.first(72).map do |p|
      { "t" => iso(Time.parse(p["startTime"])), "temp" => p["temperature"], "windDir" => p["windDirection"],
        "windMph" => p["windSpeed"].to_s[/\d+/]&.to_i, "sky" => p["shortForecast"] }
    end
  end

  # ISO-8601 duration ("PT3H", "P1DT6H") in whole hours, at least 1.
  def duration_hours(d)
    m = d.match(/P(?:(\d+)D)?(?:T(?:(\d+)H)?)?/) or return 1
    [m[1].to_i * 24 + m[2].to_i, 1].max
  end

  # Gridpoint values ("2026-12-13T08:00:00+00:00/PT3H") expanded to hourly points.
  def series(values, &convert)
    values.flat_map do |o|
      next [] if o["value"].nil?
      start, dur = o["validTime"].split("/")
      t0 = Time.parse(start)
      v = convert ? convert.call(o["value"]) : o["value"]
      Array.new(duration_hours(dur || "PT1H")) { |k| { "t" => iso(t0 + k * 3600), "v" => v.round(1) } }
    end
  end

  def grid
    p = get_json(NWS_POINT).fetch("properties")
    { "temperatureF" => series(p.dig("temperature", "values")) { |c| c * 9.0 / 5 + 32 },
      "rainChance" => series(p.dig("probabilityOfPrecipitation", "values")),
      "windMph" => series(p.dig("windSpeed", "values") || []) { |kmh| kmh * 0.621371 },
      "skyCover" => series(p.dig("skyCover", "values") || []) }
  end

  # Observed air temperatures (°F), oldest first.
  def observations
    get_json(NWS_OBS).fetch("features").reverse.filter_map do |f|
      pr = f["properties"]
      c = pr.dig("temperature", "value") or next
      { "t" => iso(Time.parse(pr["timestamp"])), "v" => (c * 9.0 / 5 + 32).round(1) }
    end
  end

  def weather
    { "hourly" => hourly, "observedF" => observations }.merge(grid)
  end

  # --- Water quality ---

  def city_samples
    get_json(DATASF).map do |r|
      value = r["data"].to_s
      num = value.delete("^0-9.").to_f
      { "date" => r["sample_date"].to_s[0, 10], "value" => value, "over" => !value.start_with?("<") && num > ENTERO_LIMIT }
    end
  end

  def city_status
    days = get_json("#{BWTF}replay").dig("stations", BEACH) || {}
    latest = days.keys.max
    latest && { "date" => latest, "status" => days[latest] }
  end

  def surfrider
    d = get_json("#{BWTF}surfrider")
    site = d.fetch("sites").find { |s| s["key"] == BEACH } or return nil
    { "value" => site["value"], "date" => site["date"], "over" => site["over"], "caution" => site["caution"],
      "stale" => site["stale"], "limit" => d["limit"], "cautionAt" => d["caution"] }
  end

  def quality
    samples = city_samples
    { "beach" => BEACH, "enteroLimit" => ENTERO_LIMIT, "cityStatus" => city_status,
      "citySample" => samples.first, "citySamples" => samples, "surfrider" => surfrider }
  end

  # --- Webcam ---

  def webcam
    id = get(STREAM_LOOKUP, accept: "text/html")[%r{youtube\.com/embed/([A-Za-z0-9_-]{11})}, 1]
    { "youtubeId" => id || FALLBACK_STREAM, "still" => "https://i.ytimg.com/vi/#{id || FALLBACK_STREAM}/hqdefault_live.jpg" }
  end
end
