# frozen_string_literal: true

# The API's v1/spotter.json: the Sofar Spotter buoy just outside Aquatic Park Cove, its latest
# readings and the last 48 hours. Built from the stored points of sofar-spotter (see
# Sources::Spotter). The app doesn't use it.
#
# A value the buoy didn't report is null. The file is static, so the ages in it are as of generatedAt.
class SpotterPayload
  PAST = 48.hours
  # The buoy reports about every 30 minutes and is fetched hourly.
  STALE_AFTER = 3.hours
  FIELDS = {
    "waves" => %w[heightM meanPeriodS peakPeriodS meanFromDeg meanSpreadDeg peakFromDeg peakSpreadDeg
                  swellHeightM swellPeriodS swellFromDeg seaHeightM seaPeriodS seaFromDeg processing],
    "wind" => %w[speedMps fromDeg processing],
    "pressure" => %w[hPa processing],
    "waterTemp" => %w[sensor1C sensor2C],
    "current" => %w[speedCmS towardDeg]
  }.freeze
  UNITS = { "heightM" => "m", "meanPeriodS" => "s", "peakPeriodS" => "s", "meanFromDeg" => "degrees", "meanSpreadDeg" => "degrees",
            "peakFromDeg" => "degrees", "peakSpreadDeg" => "degrees", "swellHeightM" => "m", "swellPeriodS" => "s", "swellFromDeg" => "degrees",
            "seaHeightM" => "m", "seaPeriodS" => "s", "seaFromDeg" => "degrees", "speedMps" => "m/s", "fromDeg" => "degrees", "towardDeg" => "degrees",
            "hPa" => "hPa", "sensor1C" => "°C", "sensor2C" => "°C", "speedCmS" => "cm/s", "lat" => "degrees", "lon" => "degrees" }.freeze
  NOTES = {
    "waves" => "Directions are where the waves come from, clockwise from north.",
    "wind" => "fromDeg is where the wind comes from, inferred by comparing it with nearby NOAA wind stations.",
    "current" => "towardDeg is where the current is going, inferred by comparing it with NOAA's flood and ebb predictions."
  }.freeze

  # Never raises: a problem with the stored points gives an empty file with an error, not a failed build.
  def self.build(series: nil, status: nil, now: Time.current)
    status ||= Sources.status(Sources::Spotter::NAME)
    # A month back, so the last reading is still there, marked stale, if the buoy goes quiet.
    series ||= Sources.read(Sources::Spotter::NAME, from: now - 1.month)
    new(series, status, now).to_h
  rescue StandardError => e
    new({}, { "lastError" => { "at" => now.utc.iso8601, "message" => "stored data can't be read: #{e.class}" } }, now).to_h
  end

  def initialize(series, status, now)
    @series, @status, @now = series, status, now
  end

  def to_h
    all = FIELDS.keys.to_h { |key| [key, points(key)] }
    latest = all.transform_values(&:last)
    newest = latest.values.compact.map { _1["t"] }.max
    age = newest && ((@now - Time.zone.parse(newest)) / 60).round
    { "version" => 1, "generatedAt" => @now.utc.iso8601, "fetchedAt" => @status["lastSuccess"], "error" => error,
      "source" => source, "position" => position,
      "latestAt" => newest, "ageMinutes" => age, "stale" => age.nil? || age > STALE_AFTER.in_minutes,
      "units" => UNITS, "notes" => NOTES, "latest" => latest,
      "history" => all.transform_values { |points| points.select { _1["t"] >= (@now - PAST).utc.iso8601 } } }
  end

  private

  def position
    [@series["position"], @series["positionEmbedded"]].compact.flatten.max_by { _1["t"] }&.slice("t", "lat", "lon")
  end

  def source
    { "id" => Sources::Spotter::ID, "name" => "Spotter buoy #{Sources::Spotter::ID}", "provider" => "Sofar Ocean",
      "url" => Sources::Spotter::PAGE, "credit" => "Sofar Ocean, Spotter buoy #{Sources::Spotter::ID}, #{Sources::Spotter::PAGE}" }
  end

  # The last fetch's error, or nil if the last fetch worked.
  def error
    e = @status["lastError"]
    e if e && e["at"] > @status["lastSuccess"].to_s
  end

  # The dashboard's readings ("hdr"), filled in with the buoy's own ("embedded") where there's
  # no hdr reading within 30 minutes.
  def points(key)
    hdr = Array(@series[key]).map { _1.merge("processing" => "hdr") }
    times = hdr.map { Time.zone.parse(_1["t"]) }
    embedded = Array(@series["#{key}Embedded"]).reject { |p| t = Time.zone.parse(p["t"]); times.any? { (_1 - t).abs < 30.minutes } }
    (hdr + embedded.map { _1.merge("processing" => "embedded") }).sort_by { _1["t"] }.map { |p| { "t" => p["t"] }.merge(FIELDS[key].to_h { [_1, p[_1]] }) }
  end
end
