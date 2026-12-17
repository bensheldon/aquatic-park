# frozen_string_literal: true

# Stored data, one file per source: sources/<source>.json on the data branch. A file holds named
# series of points, each with a time "t", its values, a "kind" and, for forecasts, "issued".
# Nothing is ever dropped; what the app sees is decided separately (see LatestPayload).
#
#   kind: "measured"   something a sensor or lab reported
#         "forecast"   a weather forecast
#         "prediction" a tide or current prediction
#         "model"      NOAA's bay model
#
# Merging a fresh fetch into a stored series:
# - A measurement is never replaced by anything that isn't a measurement.
# - A newer forecast replaces the stored forecasts over the span it covers, so predicted times
#   that shift (a high tide at 4:12 becoming 4:13) don't leave stale copies behind.
# - A newer measurement for the same time replaces the stored one (corrections win).
module Series
  module_function

  def dir = DataStore.path.join("sources")
  def file(source) = dir.join("#{source}.json")

  def read(source)
    f = file(source)
    f.exist? ? JSON.parse(f.read).fetch("series") : {}
  end

  def read_all
    return {} unless dir.exist?
    dir.glob("*.json").to_h { |f| [f.basename(".json").to_s, JSON.parse(f.read).fetch("series")] }
  end

  # Parses a fresh response and merges it into the source's file.
  def update(source, body, fetched_at)
    fresh = Sources.parse(source, body, fetched_at) or return
    stored = read(source)
    merged = (stored.keys | fresh.keys).to_h { |key| [key, merge(stored[key], fresh[key])] }
    FileUtils.mkdir_p(dir)
    file(source).write(JSON.pretty_generate({ "source" => source, "series" => merged }))
  end

  # Builds series from raw responses alone, without stored history (for specs and local builds).
  def from_raw(raw, fetched_at)
    raw.filter_map do |source, body|
      next if body.is_a?(Exception)
      fresh = Sources.parse(source, body, fetched_at) or next
      [source, fresh.transform_values { |points| merge([], points) }]
    end.to_h
  end

  def merge(stored, fresh)
    stored = Array(stored)
    fresh = Array(fresh)
    unmeasured = fresh.reject { measured?(_1) }.map { _1["t"] }
    from, to = unmeasured.min, unmeasured.max
    # Keep measurements, and forecasts outside the fresh forecast's span.
    by_time = stored.reject { |p| !measured?(p) && from && p["t"] >= from && p["t"] <= to }.to_h { [_1["t"], _1] }
    fresh.each do |p|
      next if measured?(by_time[p["t"]]) && !measured?(p)
      by_time[p["t"]] = p
    end
    by_time.values.sort_by { _1["t"] }
  end

  def measured?(point) = point&.dig("kind") == "measured"
end
