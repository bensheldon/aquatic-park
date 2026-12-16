# frozen_string_literal: true

require "json"
require "net/http"
require "time"
require "uri"

# Third-party feeds, in two steps:
#
#   Feeds.fetch_raw(now)        -> { "name" => body } raw responses (trimmed where huge), for the data branch
#   Feeds.normalize(raw, now)   -> the API's sections, built from those raw bodies
#
# Stdlib only. NOAA is queried with time_zone=gmt; every output time is ISO-8601 UTC.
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
  # NOAA's San Francisco Bay model (SFBOFS), read through NOAA's OPeNDAP server, which returns
  # just the values we ask for as plain text.
  SFBOFS = "https://opendap.co-ops.nos.noaa.gov/thredds/dodsC/NOAA/SFBOFS/MODELS"
  SFBOFS_STATION = "941-4305" # North Point, Pier 41
  FALLBACK_STREAM = "pIcWHvl_1SE"
  GRID_FIELDS = %w[temperature probabilityOfPrecipitation windSpeed skyCover].freeze

  module_function

  # --- HTTP ---

  def get(url, accept: "application/geo+json, application/json")
    uri = URI(url)
    req = Net::HTTP::Get.new(uri)
    req["User-Agent"] = USER_AGENT
    req["Accept"] = accept
    res = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 15, read_timeout: 30) { |h| h.request(req) }
    raise "#{res.code} from #{uri.host}" unless res.is_a?(Net::HTTPSuccess)
    res.body
  end

  def iso(time) = time.utc.iso8601
  def noaa_time(s) = iso(Time.strptime("#{s} UTC", "%Y-%m-%d %H:%M %Z"))
  def begin_date(now, hours_back) = (now - hours_back * 3600).utc.strftime("%Y%m%d %H:00").sub(" ", "%20")
  def noaa_url(query) = "#{NOAA}?#{query}&units=english&time_zone=gmt&format=json&application=aquatic_park"

  # --- Raw fetch ---

  def fetch_raw_names
    %w[noaa-tide-hilo noaa-current-curve noaa-current-events nws-hourly nws-grid nws-observations bwtf-replay
       bwtf-surfrider datasf-entero serc-embed sfbofs-water-temp] + WATER_TEMP_STATIONS.map { |id, _| "noaa-water-temp-#{id}" }
  end

  # Every source, fetched in parallel. Values are response bodies (String) or the Exception.
  # The big NWS responses are trimmed to the fields we use; everything else is stored as-is.
  def fetch_raw(now)
    cur = "station=SFB1205&bin=15&product=currents_predictions&begin_date=#{begin_date(now, 24)}&range=86"
    sources = {
      "noaa-tide-hilo" => -> { get(noaa_url("station=9414305&product=predictions&datum=MLLW&interval=hilo&begin_date=#{begin_date(now, 36)}&range=120")) },
      "noaa-current-curve" => -> { get(noaa_url("#{cur}&interval=30")) },
      "noaa-current-events" => -> { get(noaa_url("#{cur}&interval=max_slack")) },
      "nws-hourly" => -> { trim_hourly(get("#{NWS_POINT}/forecast/hourly")) },
      "nws-grid" => -> { trim_grid(get(NWS_POINT)) },
      "nws-observations" => -> { trim_observations(get(NWS_OBS)) },
      "bwtf-replay" => -> { get("#{BWTF}replay") },
      "bwtf-surfrider" => -> { get("#{BWTF}surfrider") },
      "datasf-entero" => -> { get(DATASF) },
      "serc-embed" => -> { get(STREAM_LOOKUP, accept: "text/html") },
      "sfbofs-water-temp" => -> { fetch_sfbofs_water_temp(now) }
    }
    WATER_TEMP_STATIONS.each do |id, _|
      sources["noaa-water-temp-#{id}"] = -> { get(noaa_url("station=#{id}&product=water_temperature&begin_date=#{begin_date(now, 48)}&range=50")) }
    end
    sources.to_h { |name, fetch| [name, Thread.new { fetch.call rescue $! }] }.transform_values(&:value)
  end

  # --- SFBOFS model water temperature at North Point, Pier 41 ---

  # The model runs four times a day, at 03, 09, 15 and 21 UTC, and each run's files appear about
  # 90 minutes later. Tries the newest runs first. Stores the run time and hourly surface
  # temperatures (°C) for the 48 hours that the run forecasts.
  def fetch_sfbofs_water_temp(now)
    sfbofs_runs(now).each do |run|
      url = "#{SFBOFS}/#{run.strftime("%Y/%m/%d")}/sfbofs.t#{run.strftime("%H")}z.#{run.strftime("%Y%m%d")}.stations.forecast.nc"
      names = parse_opendap_strings(get("#{url}.ascii?name_station", accept: "text/plain")) rescue next
      index = names.index { |n| n.include?(SFBOFS_STATION) } or raise "#{SFBOFS_STATION} isn't in the SFBOFS stations"
      # Every 10th of the 6-minute steps: hourly. Layer 0 is the surface.
      query = "time[0:10:480],temp[0:10:480][0][#{index}]".gsub("[", "%5B").gsub("]", "%5D")
      body = get("#{url}.ascii?#{query}", accept: "text/plain")
      seconds = parse_opendap_numbers(body, "time")
      celsius = parse_opendap_numbers(body, "temp")
      epoch = Time.utc(2013, 1, 1) # the files' "seconds since 2013-01-01"
      return JSON.generate({ "run" => iso(run), "station" => SFBOFS_STATION, "url" => url,
                             "times" => seconds.map { iso(epoch + _1) }, "celsius" => celsius })
    end
    raise "no SFBOFS run found"
  end

  def sfbofs_runs(now)
    latest = now.utc - 90 * 60
    first = Time.utc(latest.year, latest.month, latest.day, (latest.hour - 3) / 6 * 6 + 3)
    first -= 6 * 3600 if first > latest
    Array.new(6) { first - _1 * 6 * 3600 }
  end

  # The values after a "name[n]" line in an OPeNDAP .ascii response.
  def parse_opendap_numbers(body, name)
    section = body[/^#{name}\[[^\n]*\n(.*?)(?:\n\n|\z)/m, 1] or raise "no #{name} in SFBOFS response"
    section.lines.map { |line| line.split(",").last.to_f }.then do |values|
      # A 1-D array comes as one comma-separated line; a 3-D slice as one "[i][j], value" line each.
      section.lines.size == 1 ? section.split(",").map(&:to_f) : values
    end
  end

  def parse_opendap_strings(body)
    body.split("---").last.scan(/"([^"]*)"/).flatten.map(&:strip)
  end

  def trim_hourly(body)
    j = JSON.parse(body)
    periods = j.dig("properties", "periods").first(96).map { |p| p.slice("startTime", "temperature", "windDirection", "windSpeed", "shortForecast", "isDaytime") }
    JSON.generate({ "properties" => j["properties"].slice("updateTime", "generatedAt").merge("periods" => periods) })
  end

  def trim_grid(body)
    p = JSON.parse(body).fetch("properties")
    JSON.generate({ "properties" => p.slice("updateTime", *GRID_FIELDS) })
  end

  def trim_observations(body)
    features = JSON.parse(body).fetch("features").map do |f|
      pr = f["properties"]
      { "properties" => pr.slice("timestamp", "textDescription", "temperature", "windDirection", "windSpeed", "windGust",
                                 "barometricPressure", "relativeHumidity", "visibility") }
    end
    JSON.generate({ "features" => features })
  end

  # --- SF Bay current stations (for the app's Bay map) ---

  BAY_LAT = 37.45..38.15
  BAY_LON = -122.65..-122.1
  BAY_META = "https://api.tidesandcurrents.noaa.gov/mdapi/prod/webapi/stations.json?type=currentpredictions"

  # Every current prediction station in the bay and its max/slack events for 3 days, as one JSON
  # document: { "stations": [metadata...], "predictions": { "<id>" => <raw NOAA response> } }.
  # About 130 requests, so it runs 6 at a time.
  def fetch_bay(now)
    stations = JSON.parse(get(BAY_META)).fetch("stations")
                   .select { |s| BAY_LAT.cover?(s["lat"]) && BAY_LON.cover?(s["lng"]) }
                   .uniq { |s| s["id"] }
                   .map { |s| s.slice("id", "name", "lat", "lng", "currbin") }
    queue = Queue.new
    stations.each { |s| queue << s }
    predictions = {}
    mutex = Mutex.new
    Array.new(6) do
      Thread.new do
        while (s = (queue.pop(true) rescue nil))
          bin = s["currbin"] ? "&bin=#{s["currbin"]}" : ""
          url = noaa_url("station=#{s["id"]}#{bin}&product=currents_predictions&interval=max_slack&begin_date=#{begin_date(now, 12)}&range=84")
          body = (get(url) rescue nil) || (sleep(1) && get(url) rescue nil)
          mutex.synchronize { predictions[s["id"]] = body } if body
        end
      end
    end.each(&:join)
    raise "no bay predictions" if predictions.empty?
    JSON.generate({ "fetchedAt" => iso(now), "stations" => stations, "predictions" => predictions })
  end

  # v1/bay.json: per station, its location, mean flood/ebb directions and max/slack events.
  def bay(raw)
    d = JSON.parse(raw)
    stations = d.fetch("stations").filter_map do |s|
      body = d.dig("predictions", s["id"]) or next
      cp = (JSON.parse(body).dig("current_predictions", "cp") rescue nil)
      next if cp.blank?
      { "id" => s["id"], "name" => s["name"], "lat" => s["lat"], "lon" => s["lng"], "bin" => s["currbin"],
        "floodDir" => cp.first["meanFloodDir"], "ebbDir" => cp.first["meanEbbDir"],
        "events" => cp.map { |p| { "t" => noaa_time(p["Time"]), "type" => p["Type"], "v" => p["Velocity_Major"].to_f } } }
    end
    { "version" => 1, "fetchedAt" => d["fetchedAt"], "stations" => stations }
  end

  # --- Normalize raw -> API sections ---

  def normalize(raw, now)
    {
      "tide" => -> { tide(JSON.parse(raw.fetch("noaa-tide-hilo"))) },
      "current" => -> { current(JSON.parse(raw.fetch("noaa-current-curve")), JSON.parse(raw.fetch("noaa-current-events"))) },
      "waterTemp" => -> { water_temp(raw, now) },
      "quality" => -> { quality(raw) },
      "weather" => -> { weather(raw) },
      "webcam" => -> { webcam(raw.fetch("serc-embed")) },
      "waterTempModel" => -> { water_temp_model(JSON.parse(raw.fetch("sfbofs-water-temp"))) }
    }.transform_values { |build| build.call rescue $! }
  end

  def tide(d)
    { "station" => "9414305", "name" => "North Point, Pier 41", "datum" => "MLLW", "units" => "ft",
      "hilo" => d.fetch("predictions").map { |p| { "t" => noaa_time(p["t"]), "type" => p["type"], "v" => p["v"].to_f } } }
  end

  def current(curve, events)
    { "station" => "SFB1205", "name" => "North Point, Pier 35", "bin" => 15, "depthFt" => 12, "units" => "kt",
      "note" => "positive = flood, negative = ebb",
      "curve" => curve.dig("current_predictions", "cp").map { |p| { "t" => noaa_time(p["Time"]), "v" => p["Velocity_Major"].to_f } },
      "events" => events.dig("current_predictions", "cp").map { |p| { "t" => noaa_time(p["Time"]), "type" => p["Type"], "v" => p["Velocity_Major"].to_f } } }
  end

  # First station with a reading in the last 3 h.
  def water_temp(raw, now)
    WATER_TEMP_STATIONS.each do |id, name|
      body = raw["noaa-water-temp-#{id}"] or next
      d = JSON.parse(body) rescue next
      readings = (d["data"] || []).filter_map { |p| { "t" => noaa_time(p["t"]), "v" => p["v"].to_f } unless p["v"].to_s.empty? }
      last = readings.last
      next unless last && now - Time.parse(last["t"]) < 3 * 3600
      return { "station" => id, "name" => name, "units" => "F", "latest" => last, "history" => readings }
    end
    raise "no water temperature station has a recent reading"
  end

  # The model's forecast at North Point, Pier 41, in °F.
  def water_temp_model(d)
    { "station" => "9414305", "name" => "North Point, Pier 41", "source" => "NOAA SFBOFS model", "units" => "F",
      "run" => d.fetch("run"),
      "points" => d.fetch("times").zip(d.fetch("celsius")).map { |t, c| { "t" => t, "v" => (c * 9 / 5.0 + 32).round(1) } } }
  end

  def duration_hours(d)
    m = d.match(/P(?:(\d+)D)?(?:T(?:(\d+)H)?)?/) or return 1
    [m[1].to_i * 24 + m[2].to_i, 1].max
  end

  def series(values, &convert)
    Array(values).flat_map do |o|
      next [] if o["value"].nil?
      start, dur = o["validTime"].split("/")
      t0 = Time.parse(start)
      v = convert ? convert.call(o["value"]) : o["value"]
      Array.new(duration_hours(dur || "PT1H")) { |k| { "t" => iso(t0 + k * 3600), "v" => v.round(1) } }
    end
  end

  def weather(raw)
    hourly = JSON.parse(raw.fetch("nws-hourly")).dig("properties", "periods").first(72).map do |p|
      { "t" => iso(Time.parse(p["startTime"])), "temp" => p["temperature"], "windDir" => p["windDirection"],
        "windMph" => p["windSpeed"].to_s[/\d+/]&.to_i, "sky" => p["shortForecast"] }
    end
    g = JSON.parse(raw.fetch("nws-grid")).fetch("properties")
    observed = (JSON.parse(raw["nws-observations"]).fetch("features").reverse.filter_map do |f|
      pr = f["properties"]
      c = pr.dig("temperature", "value") or next
      { "t" => iso(Time.parse(pr["timestamp"])), "v" => (c * 9.0 / 5 + 32).round(1) }
    end rescue [])
    { "hourly" => hourly, "observedF" => observed,
      "temperatureF" => series(g.dig("temperature", "values")) { |c| c * 9.0 / 5 + 32 },
      "rainChance" => series(g.dig("probabilityOfPrecipitation", "values")),
      "windMph" => series(g.dig("windSpeed", "values")) { |kmh| kmh * 0.621371 },
      "skyCover" => series(g.dig("skyCover", "values")) }
  end

  def quality(raw)
    samples = JSON.parse(raw.fetch("datasf-entero")).map do |r|
      value = r["data"].to_s
      { "date" => r["sample_date"].to_s[0, 10], "value" => value,
        "over" => !value.start_with?("<") && value.delete("^0-9.").to_f > ENTERO_LIMIT }
    end
    days = (JSON.parse(raw["bwtf-replay"]).dig("stations", BEACH) rescue nil) || {}
    status = days.keys.max&.then { |d| { "date" => d, "status" => days[d] } }
    sr = JSON.parse(raw["bwtf-surfrider"]) rescue nil
    site = sr && sr["sites"]&.find { |s| s["key"] == BEACH }
    surfrider = site && { "value" => site["value"], "date" => site["date"], "over" => site["over"], "caution" => site["caution"],
                          "stale" => site["stale"], "limit" => sr["limit"], "cautionAt" => sr["caution"] }
    { "beach" => BEACH, "enteroLimit" => ENTERO_LIMIT, "cityStatus" => status,
      "citySample" => samples.first, "citySamples" => samples, "surfrider" => surfrider }
  end

  def webcam(html)
    id = html[%r{youtube\.com/embed/([A-Za-z0-9_-]{11})}, 1] || FALLBACK_STREAM
    { "youtubeId" => id, "still" => "https://i.ytimg.com/vi/#{id}/hqdefault_live.jpg" }
  end
end
