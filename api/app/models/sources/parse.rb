# frozen_string_literal: true

# Turns each source's raw response into points to store (see Sources). Times are ISO 8601 UTC;
# water quality samples are dated, so their "t" is a date.
module Sources
  module Parse
  module_function

  def parse(source, body, fetched_at)
    fetched = Fetch.iso(fetched_at)
    case source
    when "noaa-tide-hilo"
      { "hilo" => mark(Fetch.tide(JSON.parse(body))["hilo"], "prediction", fetched) }
    when "noaa-current-curve"
      cp = JSON.parse(body).dig("current_predictions", "cp")
      { "curve" => mark(cp.map { |p| { "t" => Fetch.noaa_time(p["Time"]), "v" => p["Velocity_Major"].to_f } }, "prediction", fetched) }
    when "noaa-current-events"
      cp = JSON.parse(body).dig("current_predictions", "cp")
      { "events" => mark(cp.map { |p| { "t" => Fetch.noaa_time(p["Time"]), "type" => p["Type"], "v" => p["Velocity_Major"].to_f } },
                         "prediction", fetched) }
    when "noaa-sfbofs-water-temp"
      d = JSON.parse(body)
      points = d.fetch("times").zip(d.fetch("celsius")).map { |t, c| { "t" => t, "v" => (c * 9 / 5.0 + 32).round(1) } }
      { "temperatureF" => mark(points, "model", d.fetch("run")) }
    when "nws-grid"
      g = JSON.parse(body).fetch("properties")
      issued = g["updateTime"] ? Fetch.iso(Time.parse(g["updateTime"])) : fetched
      { "temperatureF" => mark(Fetch.series(g.dig("temperature", "values")) { |c| c * 9.0 / 5 + 32 }, "forecast", issued),
        "rainChance" => mark(Fetch.series(g.dig("probabilityOfPrecipitation", "values")), "forecast", issued),
        "windMph" => mark(Fetch.series(g.dig("windSpeed", "values")) { |kmh| kmh * 0.621371 }, "forecast", issued),
        "skyCover" => mark(Fetch.series(g.dig("skyCover", "values")), "forecast", issued) }
    when "nws-hourly"
      pr = JSON.parse(body).fetch("properties")
      issued = pr["updateTime"] ? Fetch.iso(Time.parse(pr["updateTime"])) : fetched
      hourly = pr.fetch("periods").map do |p|
        { "t" => Fetch.iso(Time.parse(p["startTime"])), "temp" => p["temperature"], "windDir" => p["windDirection"],
          "windMph" => p["windSpeed"].to_s[/\d+/]&.to_i, "sky" => p["shortForecast"] }
      end
      { "hourly" => mark(hourly, "forecast", issued) }
    when "nws-observations"
      observed = JSON.parse(body).fetch("features").filter_map do |f|
        pr = f["properties"]
        c = pr.dig("temperature", "value") or next
        { "t" => Fetch.iso(Time.parse(pr["timestamp"])), "v" => (c * 9.0 / 5 + 32).round(1) }
      end
      { "temperatureF" => mark(observed, "measured") }
    when "datasf-entero"
      samples = JSON.parse(body).map do |r|
        value = r["data"].to_s
        { "t" => r["sample_date"].to_s[0, 10], "value" => value,
          "over" => !value.start_with?("<") && value.delete("^0-9.").to_f > Fetch::ENTERO_LIMIT }
      end
      { "samples" => mark(samples, "measured") }
    when "bwtf-replay"
      days = JSON.parse(body).dig("stations", Fetch::BEACH) || {}
      { "status" => mark(days.map { |date, status| { "t" => date, "status" => status } }, "measured") }
    when "open-meteo-air-quality"
      h = JSON.parse(body).fetch("hourly")
      points = h.fetch("time").zip(h.fetch("us_aqi")).filter_map { |t, v| { "t" => "#{t}:00Z", "v" => v } unless v.nil? }
      { "usAqi" => mark(points, "model", fetched) }
    when "serc-embed"
      id = body[%r{youtube\.com/embed/([A-Za-z0-9_-]{11})}, 1] or raise "no YouTube ID in SERC's embed"
      { "stream" => mark([{ "t" => fetched, "youtubeId" => id }], "measured") }
    when Spotter::NAME
      Spotter.parse(body)
    when "noaa-bay-currents"
      # Each station's slack and max events, with the station's details on every event.
      events = Fetch.bay(body).fetch("stations").flat_map do |st|
        details = { "station" => st["id"] }.merge(st.slice("name", "lat", "lon", "bin", "floodDir", "ebbDir"))
        st["events"].map { |e| e.merge(details) }
      end
      { "events" => mark(events, "prediction", fetched) }
    when "bwtf-surfrider"
      sr = JSON.parse(body)
      site = sr["sites"]&.find { |s| s["key"] == Fetch::BEACH } or return { "samples" => [] }
      { "samples" => mark([{ "t" => site["date"], "value" => site["value"], "over" => site["over"], "caution" => site["caution"], "stale" => site["stale"],
                             "limit" => sr["limit"], "cautionAt" => sr["caution"] }], "measured") }
    end
  end

  def mark(points, kind, issued = nil)
    points.map { |p| p.merge("kind" => kind, "issued" => issued).compact }
  end
end
end
