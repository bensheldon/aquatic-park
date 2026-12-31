# frozen_string_literal: true

# The Sofar Ocean Spotter buoy just outside Aquatic Park Cove, SPOT-33648C. Its readings are only
# stored for now; nothing uses them yet. Its public page (PAGE) gives every visitor a view token, which
# downloads the page's two CSVs. The token is used for one run, and never stored or logged.
module Sources
  module Spotter
    NAME = "sofar-spotter"
    ID = "SPOT-33648C"
    PAGE = "https://spotter.sofarocean.com/public/#{ID}"
    API = "https://api.sofarocean.com/fetch"
    CSVS = { "embedded" => "download", "mooring" => "download-sensor-data" }.freeze
    # The buoy reports waves every 30 minutes, so it's never fetched more often than that.
    MIN_INTERVAL = 30.minutes
    # Each fetch asks for the time since the newest stored reading, with some overlap for late reports.
    # Not since the last success: the buoy can go quiet, and send what it measured later.
    OVERLAP = 3.hours
    MAX_HISTORY = 48.hours

    # The first CSV's column for each value we keep. Values are stored as Sofar reports them. Its wave
    # rows come twice, "hdr" and "embedded" (worked out on the buoy), at different times, so they're
    # stored as separate series: "waves" and "wavesEmbedded", and so on.
    EMBEDDED = {
      "waves" => { "heightM" => "Significant Wave Height (m)", "meanPeriodS" => "Mean Period (s)", "peakPeriodS" => "Peak Period (s)",
                   "meanDirectionDeg" => "Mean Direction (deg)", "meanSpreadDeg" => "Mean Directional Spread (deg)",
                   "peakDirectionDeg" => "Peak Direction (deg)", "peakSpreadDeg" => "Peak Directional Spread (deg)",
                   # The waves split into two frequency bands. Only hdr rows have them.
                   "partition0HeightM" => "Partition0 Significant Wave Height (m)", "partition0PeriodS" => "Partition0 Mean Period (s)",
                   "partition0DirectionDeg" => "Partition0 Mean Direction (deg)",
                   "partition1HeightM" => "Partition1 Significant Wave Height (m)", "partition1PeriodS" => "Partition1 Mean Period (s)",
                   "partition1DirectionDeg" => "Partition1 Mean Direction (deg)" },
      "wind" => { "speedMps" => "Wind Speed (m/s)", "directionDeg" => "Wind Direction (deg)" },
      "pressure" => { "hPa" => "Mean Barometric Pressure (hPa)" },
      "position" => { "lat" => "Latitude (deg)", "lon" => "Longitude (deg)" }
    }.freeze
    # The second CSV has one row per value: its type, sensor and unit, and where we keep it.
    MOORING = {
      %w[bm_soft_temperature_mean 1 °C] => %w[waterTemp sensor1C],
      %w[aanderaa_temperature_mean 2 °C] => %w[waterTemp sensor2C],
      %w[aanderaa_abs_speed_mean 2 cm/s] => %w[current speedCmS],
      %w[aanderaa_direction_circ_mean 2 rad] => %w[current directionRad]
    }.freeze

    module_function

    # Whether the last try, successful or not, was at least MIN_INTERVAL ago.
    def due?(now)
      status = Sources.status(NAME)
      last = [status["lastSuccess"], status.dig("lastError", "at")].compact.max
      last.nil? || now - Time.zone.parse(last) >= MIN_INTERVAL
    end

    # Both CSVs, as one JSON document: { "embedded" => csv, "mooring" => csv }.
    def fetch(now)
      token = JSON.parse(Fetch.get("#{API}/get-view-token?domain=spotters")).dig("data", "viewToken")
      raise "no view token from Sofar" if token.blank?
      last = Sources.read(NAME, from: now - MAX_HISTORY).values.flatten.map { _1["t"] }.max
      from = [last ? Time.zone.parse(last) - OVERLAP : now - MAX_HISTORY, now - MAX_HISTORY].max
      query = { spotterId: ID, startDate: from.utc.iso8601(3), endDate: now.utc.iso8601(3), processingSources: "all" }.to_query
      csvs = CSVS.transform_values do |path|
        # Net::HTTP returns raw bytes; the units have a "°".
        Fetch.get("#{API}/#{path}?#{query}", accept: "text/csv", headers: { "view_token" => token }).dup.force_encoding("UTF-8")
      end
      JSON.generate(csvs)
    end

    # The points in both CSVs. Raises if either isn't the format we know, so the fetch counts as
    # failed and what's stored stays. An empty CSV, or one with only its header row, is fine: the buoy
    # was quiet.
    def parse(body)
      csvs = JSON.parse(body)
      parse_embedded(csvs.fetch("embedded")).merge(parse_mooring(csvs.fetch("mooring")))
                                            .transform_values { |points| Parse.mark(points, "measured") }
    end

    # Only the wave rows, every 30 minutes; the rows between them have just a position and pressure.
    def parse_embedded(csv)
      height = EMBEDDED["waves"]["heightM"]
      rows = rows(csv, ["Epoch Time", "Processing Source", *EMBEDDED.values.flat_map(&:values)]).select { number(_1[height]) }
      rows.each_with_object({}) do |row, out|
        t = Fetch.iso(Time.at(Integer(row["Epoch Time"], 10)))
        suffix = row["Processing Source"] == "hdr" ? "" : "Embedded"
        EMBEDDED.each do |series, columns|
          values = columns.transform_values { |column| number(row[column]) }
          (out["#{series}#{suffix}"] ||= []) << { "t" => t }.merge(values) if values.values.any?
        end
      end
    end

    def parse_mooring(csv)
      rows(csv, %w[utc_timestamp sensor_position data_type units value]).each_with_object({}) do |row, out|
        series, field = MOORING[row.values_at("data_type", "sensor_position", "units")]
        value = series && number(row["value"]) or next
        t = Fetch.iso(Time.iso8601(row["utc_timestamp"]))
        ((out[series] ||= {})[t] ||= { "t" => t })[field] = value
      end.transform_values(&:values)
    end

    # A CSV's rows as hashes. Sofar's CSVs have no quoted cells.
    def rows(csv, columns)
      header, *lines = csv.delete_prefix("\uFEFF").lines(chomp: true).reject(&:empty?).map { _1.split(",", -1) }
      return [] if header.nil?
      missing = columns - header
      raise "Sofar's CSV has changed: no #{missing.first}" if missing.any?
      raise "Sofar's CSV has changed: rows don't match the header" if lines.any? { _1.size != header.size }
      lines.map { header.zip(_1).to_h }
    end

    # A cell's number, or nil for an empty one ("-"). Anything else raises.
    def number(cell) = ["-", ""].include?(cell) ? nil : Float(cell)
  end
end
