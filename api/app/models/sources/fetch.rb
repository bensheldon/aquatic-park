# frozen_string_literal: true

require "json"
require "net/http"
require "time"
require "uri"

# Fetching the third-party sources: Sources::Fetch.fetch_raw(now) returns { "name" => body },
# the raw responses (trimmed where huge), for the data branch's raw archive. Sources::Parse turns
# each into points, Sources stores them, and LatestPayload builds the API from the stored points.
#
# Stdlib only. NOAA is queried with time_zone=gmt; every output time is ISO-8601 UTC.
module Sources
  module Fetch
  USER_AGENT = "AquaticParkSwim/1.0 (github.com aquatic-park)"
  NOAA = "https://api.tidesandcurrents.noaa.gov/api/prod/datagetter"
  NWS_POINT = "https://api.weather.gov/gridpoints/MTR/85,107"
  NWS_OBS = "https://api.weather.gov/stations/SFOC1/observations?limit=100"
  BWTF = "https://bwtf-sf.vercel.app/api/today/"
  DATASF = "https://data.sf.gov/resource/v3fv-x3ux.json?source=BAY%23211_SL&analyte=ENTERO&$order=sample_date%20DESC&$limit=5"
  STREAM_LOOKUP = "https://serc-live-webcam.ps-07f.workers.dev/embed"
  BEACH = "BAY#211_SL"
  ENTERO_LIMIT = 104
  # NOAA's San Francisco Bay model (SFBOFS), read through NOAA's OPeNDAP server, which returns
  # just the values we ask for as plain text.
  SFBOFS = "https://opendap.co-ops.nos.noaa.gov/thredds/dodsC/NOAA/SFBOFS/MODELS"
  SFBOFS_STATION = "941-4305" # North Point, Pier 41
  # Open-Meteo's air quality forecast (from the CAMS model) at Aquatic Park: hourly US AQI, a day
  # back and 5 days ahead. No key needed.
  AIR_QUALITY = "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=37.8065&longitude=-122.4233" \
                "&hourly=us_aqi&past_days=1&forecast_days=5&timezone=UTC"
  FALLBACK_STREAM = "pIcWHvl_1SE"
  GRID_FIELDS = %w[temperature probabilityOfPrecipitation windSpeed skyCover].freeze

  module_function

  # --- HTTP ---

  def get(url, accept: "application/geo+json, application/json", headers: {})
    uri = URI(url)
    req = Net::HTTP::Get.new(uri)
    req["User-Agent"] = USER_AGENT
    req["Accept"] = accept
    headers.each { |name, value| req[name] = value }
    res = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 15, read_timeout: 30) { |h| h.request(req) }
    raise "#{res.code} from #{uri.host}" unless res.is_a?(Net::HTTPSuccess)
    res.body
  end

  def iso(time) = time.utc.iso8601
  def noaa_time(s) = iso(Time.strptime("#{s} UTC", "%Y-%m-%d %H:%M %Z"))
  def begin_date(now, hours_back) = (now - hours_back * 3600).utc.strftime("%Y%m%d %H:00").sub(" ", "%20")
  def noaa_url(query) = "#{NOAA}?#{query}&units=english&time_zone=gmt&format=json&application=aquatic_park"

  # --- Raw fetch ---

  # What each source is, for people: the name the app shows, who provides it, what the provider calls
  # it, what the app uses it for, and its web page. Published in v1/latest.json's "sources".
  INFO = {
    "noaa-tide-hilo" => ["NOAA tide predictions", "NOAA CO-OPS", "Tide Predictions, 9414305 North Point, Pier 41", "High and low tide times",
      "https://tidesandcurrents.noaa.gov/noaatidepredictions.html?id=9414305"],
    "noaa-current-curve" => ["NOAA current predictions", "NOAA CO-OPS", "Current Predictions, SFB1204 Alcatraz Island, southwest of", "The current's speed through the day",
      "https://tidesandcurrents.noaa.gov/noaacurrents/Predictions?id=SFB1204_18"],
    "noaa-current-events" => ["NOAA current events", "NOAA CO-OPS", "Current Predictions (max/slack), SFB1204", "Max flood, max ebb and slack times",
      "https://tidesandcurrents.noaa.gov/noaacurrents/Predictions?id=SFB1204_18"],
    "noaa-sfbofs-water-temp" => ["NOAA water temperature", "NOAA", "SFBOFS, Pier 41", "Water temperature",
      "https://tidesandcurrents.noaa.gov/ofs/sfbofs/sfbofs.html"],
    "nws-hourly" => ["NWS hourly forecast", "National Weather Service", "Hourly forecast, MTR 85,107", "Sky, temperature and wind each hour",
      "https://forecast.weather.gov/MapClick.php?lat=37.8065&lon=-122.4233"],
    "nws-grid" => ["NWS forecast details", "National Weather Service", "Gridpoint forecast data, MTR 85,107", "Temperature, rain chance, wind, cloud cover",
      "https://forecast.weather.gov/MapClick.php?lat=37.8065&lon=-122.4233"],
    "nws-observations" => ["NWS air temperature", "National Weather Service", "Observations, SFOC1", "Air temperature up to now",
      "https://www.weather.gov/wrh/timeseries?site=SFOC1"],
    "datasf-entero" => ["SFPUC water quality", "DataSF", "Dataset v3fv-x3ux, BAY#211_SL", "The city's bacteria samples",
      "https://data.sf.gov/d/v3fv-x3ux"],
    "bwtf-replay" => ["Surfrider beach status", "Surfrider SF", "bwtf-sf.vercel.app", "The city's beach warnings. National Park Service closures may not appear.",
      "https://bwtf-sf.vercel.app/"],
    "bwtf-surfrider" => ["Surfrider water quality", "Surfrider SF", "bwtf-sf.vercel.app", "Surfrider's bacteria sample",
      "https://bwtf-sf.vercel.app/"],
    "open-meteo-air-quality" => ["Open-Meteo air quality", "Open-Meteo", "Air Quality API (CAMS)", "Hourly AQI",
      "https://open-meteo.com/"],
    "serc-embed" => ["SERC webcam", "South End Rowing Club", "Webcam page", "The YouTube stream for the webcam",
      "https://serc.com/"],
    "noaa-bay-currents" => ["NOAA Bay currents", "NOAA CO-OPS", "Current Predictions, Bay stations", "The Bay map",
      "https://tidesandcurrents.noaa.gov/noaacurrents/Stations?g=698"]
  }.freeze

  def source_names
    %w[noaa-tide-hilo noaa-current-curve noaa-current-events nws-hourly nws-grid nws-observations bwtf-replay
       bwtf-surfrider datasf-entero serc-embed noaa-sfbofs-water-temp open-meteo-air-quality]
  end

  # Every source, fetched in parallel. Values are response bodies (String) or the Exception.
  # The big NWS responses are trimmed to the fields we use; everything else is stored as-is.
  # How far ahead the current events and tides are fetched: 92 days.
  AHEAD_HOURS = 92 * 24

  def fetch_raw(now)
    # The 30-minute curve: a day back and 9 ahead (NOAA allows at most 31 days of it). The slack
    # and peak times and the tide's highs and lows: 92 days ahead, for v1/days, which draws the
    # curve from them past where the curve ends.
    cur = "station=SFB1204&bin=18&product=currents_predictions&begin_date=#{begin_date(now, 24)}"
    sources = {
      "noaa-tide-hilo" => -> { get(noaa_url("station=9414305&product=predictions&datum=MLLW&interval=hilo&begin_date=#{begin_date(now, 36)}&range=#{36 + AHEAD_HOURS}")) },
      "noaa-current-curve" => -> { get(noaa_url("#{cur}&range=240&interval=30")) },
      "noaa-current-events" => -> { get(noaa_url("#{cur}&range=#{24 + AHEAD_HOURS}&interval=max_slack")) },
      "nws-hourly" => -> { trim_hourly(get("#{NWS_POINT}/forecast/hourly")) },
      "nws-grid" => -> { trim_grid(get(NWS_POINT)) },
      "nws-observations" => -> { trim_observations(get(NWS_OBS)) },
      "bwtf-replay" => -> { get("#{BWTF}replay") },
      "bwtf-surfrider" => -> { get("#{BWTF}surfrider") },
      "datasf-entero" => -> { get(DATASF) },
      "serc-embed" => -> { get(STREAM_LOOKUP, accept: "text/html") },
      "noaa-sfbofs-water-temp" => -> { fetch_sfbofs_water_temp(now) },
      "open-meteo-air-quality" => -> { get(AIR_QUALITY) }
    }
    sources[Spotter::NAME] = -> { Spotter.fetch(now) } if Spotter.due?(now)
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
    # Hours since the last run time (03, 09, 15 or 21 UTC). Ruby's % is never negative, so this
    # also works before 03 UTC, when the last run was the previous day's 21 UTC run.
    hour = Time.utc(latest.year, latest.month, latest.day, latest.hour)
    first = hour - ((latest.hour - 3) % 6) * 3600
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

  # --- Parsing helpers ---

  def tide(d)
    { "station" => "9414305", "name" => "North Point, Pier 41", "datum" => "MLLW", "units" => "ft",
      "hilo" => d.fetch("predictions").map { |p| { "t" => noaa_time(p["t"]), "type" => p["type"], "v" => p["v"].to_f } } }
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

  def webcam(id)
    id ||= FALLBACK_STREAM
    { "youtubeId" => id, "still" => "https://i.ytimg.com/vi/#{id}/hqdefault_live.jpg" }
  end
end
end
