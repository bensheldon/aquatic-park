# frozen_string_literal: true

# A rolling 48 hours of the past, so the app can scroll back through data that the sources have
# already dropped. Each source only returns from about now onward (forecasts) or a few hours back
# (the water temperature model). After every fetch, the past part of each series is kept in
# latest/history.json. When the API is built, those kept points go in front of the fresh ones.
#
# For forecasts, a past hour keeps the last forecast made for it, not a measurement.
module History
  KEEP = 48.hours
  # The series that get history: [section, key].
  SERIES = [%w[weather hourly], %w[weather temperatureF], %w[weather windMph], %w[weather rainChance],
            %w[weather skyCover], %w[waterTemp history]].freeze

  module_function

  def file = DataStore.path.join("latest", "history.json")

  def read
    file.exist? ? JSON.parse(file.read) : {}
  end

  # Updates latest/history.json from freshly built sections.
  def record(sections, now)
    history = merge(read, sections, now)
    file.write(JSON.pretty_generate(history))
    history
  end

  # The kept points and the fresh ones, as { "section.key" => [points] }.
  def merge(history, sections, now)
    SERIES.to_h do |section, key|
      name = "#{section}.#{key}"
      [name, combine(history[name], sections.dig(section, key), now)]
    end.compact_blank
  end

  # Puts the kept points in front of each fresh series, in place.
  def apply(sections, history, now)
    SERIES.each do |section, key|
      fresh = sections.dig(section, key) or next
      sections[section][key] = combine(history["#{section}.#{key}"], fresh, now)
    end
    sections
  end

  # Kept points from before the fresh series starts, then the fresh series. Nothing older than 48 h.
  def combine(kept, fresh, now)
    fresh = Array(fresh)
    start = fresh.first&.then { Time.parse(_1["t"]) }
    old = Array(kept).select { |p| t = Time.parse(p["t"]); t >= now - KEEP && (start.nil? || t < start) }
    (old + fresh).select { |p| Time.parse(p["t"]) >= now - KEEP }
  end
end
