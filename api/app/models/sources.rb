# frozen_string_literal: true

# Stored data, kept separately for each source in the data branch:
#
#   sources/<source>/status.json    when the source last succeeded, and its last error
#   sources/<source>/YYYY-MM.jsonl  that month's points, one JSON object per line, each naming its
#                                   series: {"series":"curve","t":"…","v":1.2,"kind":"prediction"}
#
# One point per line, so a diff of a month file shows exactly which points changed.
#
# A point has a time "t", its values, a "kind" and, for forecasts, "issued":
#
#   kind: "measured"   something a sensor or lab reported
#         "forecast"   a weather forecast
#         "prediction" a tide or current prediction
#         "model"      NOAA's bay model
#
# A water test's "t" is the day it was sampled. Its other times, such as when the result was reported,
# are different for each source: see DatasfEntero and BwtfSurfrider.
#
# This is the only copy of the data. Nothing is ever dropped. Sources are fetched with
# Sources::Fetch and turned into points with Sources::Parse. What the app sees is decided
# separately, in LatestPayload and BayPayload.
#
# Each source is updated on its own, so sources can be updated in parallel. A fetch only rewrites
# the months its points fall in; older months never change, so git stores them once.
#
# Merging fresh points into stored ones:
# - A measurement is never replaced by anything that isn't a measurement.
# - A newer forecast replaces the stored forecasts over the span it covers, so predicted times
#   that shift (a high tide at 4:12 becoming 4:13) don't leave stale copies behind.
# - A newer measurement for the same time replaces the stored one (corrections win). A water test
#   keeps the report time it was first stored with.
module Sources
  # How long a source can go without succeeding before `data:check` fails. Every source is
  # fetched hourly; NOAA's bay model only runs every 6 hours.
  STALE_AFTER = Hash.new(3.hours).merge("noaa-sfbofs-water-temp" => 9.hours)

  # Sources that are only stored for now. They're left out of summary and read_all, so nothing about
  # them, good or bad, reaches v1/latest.json, v1/days or `data:check`.
  SEPARATE = %w[sofar-spotter].freeze

  # The currents, tides and weather. The website isn't published if nothing at all is stored for one
  # of them (see `data:present`). Old data is fine.
  NEEDED = %w[noaa-current-curve noaa-current-events noaa-tide-hilo nws-hourly nws-grid].freeze

  module_function

  # The data directory, a checkout of the data branch (see bin/data).
  def path = Rails.configuration.data_path
  def dir = path.join("sources")
  def folder(source) = dir.join(source)

  # Records one fetch of a source: the response (a String) or the error (an Exception). A
  # response that doesn't parse counts as a failure too: NOAA, for one, sometimes answers 200 with
  # an error message instead of data. Returns the body, or the Exception if the fetch failed.
  def record(source, body, fetched_at)
    unless body.is_a?(Exception)
      begin
        fresh = Parse.parse(source, body, fetched_at)
        store(source, with_times(source, fresh, fetched_at)) if fresh
      rescue StandardError => e
        body = e
      end
    end
    status = status(source)
    if body.is_a?(Exception)
      status["lastError"] = { "at" => fetched_at.utc.iso8601, "message" => body.message }
    else
      status["lastSuccess"] = fetched_at.utc.iso8601
    end
    write(folder(source).join("status.json"), status)
    body
  end

  # Water test results also store when they were reported, which each source knows differently.
  def with_times(source, fresh, fetched_at)
    tests = [DatasfEntero, BwtfSurfrider].find { _1::NAME == source } or return fresh
    at = Fetch.iso(fetched_at)
    last_fetch = status(source)["lastSuccess"]&.then { _1 if _1 < at }
    fresh.transform_values do |samples|
      samples.map do |sample|
        file = folder(source).join("#{month_of(sample)}.jsonl")
        stored = read_month(file)["samples"]&.find { _1["t"] == sample["t"] } if file.exist?
        tests.with_times(sample, stored, at, last_fetch)
      end
    end
  end

  def status(source)
    f = folder(source).join("status.json")
    f.exist? ? JSON.parse(f.read) : { "source" => source }
  end

  # When the data was last fetched (the newest success of any source), and the sources whose
  # last fetch failed: { "fetchedAt" => time, "errors" => { source => message } }.
  def summary
    statuses = shared_names.map { status(_1) }
    errors = statuses.select { |s| s["lastError"] && s["lastError"]["at"] > s["lastSuccess"].to_s }
                     .to_h { [_1["source"], _1["lastError"]["message"]] }
    { "fetchedAt" => statuses.filter_map { _1["lastSuccess"] }.max, "errors" => errors }
  end

  # Every source, with what it is and its fetched at: when the API last refreshed its copy of
  # that source's data (its last successful fetch; nil if it never succeeded).
  def catalog
    Fetch::INFO.map do |name, (display_name, provider, source, usage)|
      { "name" => name, "displayName" => display_name, "provider" => provider, "source" => source, "usage" => usage,
        "fetchedAt" => status(name)["lastSuccess"] }
    end
  end

  # Sources that haven't succeeded within STALE_AFTER: { name => last success or nil }.
  def stale(now = Time.current)
    (Fetch.source_names + ["noaa-bay-currents"]).each_with_object({}) do |source, out|
      at = status(source)["lastSuccess"]&.then { Time.zone.parse(_1) }
      out[source] = at if at.nil? || now - at > STALE_AFTER[source]
    end
  end

  # The NEEDED sources with nothing stored.
  def missing = NEEDED.reject { |source| folder(source).glob("*.jsonl").any?(&:size?) }

  # The newest day the beach status is for, if it's before yesterday in San Francisco, or "none".
  # Its source can answer every hour with old days, which `stale` doesn't notice.
  def old_beach_status(now = Time.current)
    newest = Array(read("bwtf-replay", from: now - 120.days)["status"]).map { _1["t"] }.max
    yesterday = now.in_time_zone("America/Los_Angeles").to_date - 1
    (newest || "none") if newest.nil? || newest < yesterday.iso8601
  end

  # A source's series from the month of `from` onward: { key => points }.
  def read(source, from:)
    month = from.utc.strftime("%Y-%m")
    files = folder(source).glob("[0-9][0-9][0-9][0-9]-[0-9][0-9].jsonl").select { _1.basename(".jsonl").to_s >= month }.sort
    files.each_with_object({}) do |f, out|
      read_month(f).each { |key, points| (out[key] ||= []).concat(points) }
    end
  end

  def read_all(from:)
    shared_names.to_h { [_1, read(_1, from: from)] }.compact_blank
  end

  # The stored sources that v1/latest.json and v1/days are built from.
  def shared_names = dir.exist? ? dir.children.select(&:directory?).map { _1.basename.to_s } - SEPARATE : []

  # Merges fresh points ({ key => points }) into the month files they fall in.
  def store(source, fresh)
    months = fresh.values.flatten.map { month_of(_1) }.uniq
    months.each do |month|
      f = folder(source).join("#{month}.jsonl")
      stored = f.exist? ? read_month(f) : {}
      fresh.each do |key, points|
        in_month = points.select { month_of(_1) == month }
        stored[key] = merge(stored[key], in_month) if in_month.any?
      end
      write_month(f, stored)
    end
  end

  def write_month(file, series)
    FileUtils.mkdir_p(file.dirname)
    file.write(series.sort.flat_map { |key, points| points.map { JSON.generate({ "series" => key }.merge(_1)) + "\n" } }.join)
  end

  # Series built from raw responses alone, without anything stored (for specs and local builds).
  def from_raw(raw, fetched_at)
    raw.filter_map do |source, body|
      next if body.is_a?(Exception)
      fresh = Parse.parse(source, body, fetched_at) or next
      [source, fresh.transform_values { |points| merge([], points) }]
    end.to_h
  end

  # Points that name a "station" (the Bay map's) are merged separately for each station.
  def merge(stored, fresh)
    stored = Array(stored)
    fresh = Array(fresh)
    if (stored + fresh).any? { _1.key?("station") }
      stations = (stored + fresh).map { _1["station"] }.uniq
      return stations.flat_map { |id| merge_points(stored.select { _1["station"] == id }, fresh.select { _1["station"] == id }) }
                     .sort_by { [_1["t"], _1["station"].to_s] }
    end
    merge_points(stored, fresh)
  end

  def merge_points(stored, fresh)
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

  # When a raw/YYYY/MM/DD/HHMMZ snapshot (archived until December 2026) was fetched. The folder
  # name is in UTC (the Z).
  def snapshot_time(dir)
    Time.strptime("#{dir.relative_path_from(path.join("raw"))} UTC", "%Y/%m/%d/%H%MZ %Z").utc
  end

  def measured?(point) = point&.dig("kind") == "measured"
  def month_of(point) = point["t"][0, 7]

  # A month file's lines, grouped back into { series => points }.
  def read_month(file)
    file.each_line.filter_map { |line| JSON.parse(line) unless line.strip.empty? }
        .group_by { _1["series"] }.transform_values { |points| points.map { _1.except("series") } }
  end

  def write(file, data)
    FileUtils.mkdir_p(file.dirname)
    file.write(JSON.pretty_generate(data))
  end
end
