# frozen_string_literal: true

require "zlib"

# Raw feed responses in the data directory, a checkout of the `data` branch (see bin/data).
#
#   raw/YYYY/MM/DD/HHMMZ/<source>.json.gz   one snapshot per fetch, gzipped, kept forever
#   raw/YYYY/MM/DD/HHMMZ/manifest.json      when it ran, which sources failed
#   latest/<source>.json                    the newest good response for each source
#   latest/manifest.json
class DataStore
  def self.path = Rails.configuration.data_path

  # Writes one fetch. A failed source (an Exception) keeps its previous file in latest/.
  def self.write(raw, fetched_at)
    snapshot = path.join("raw", fetched_at.utc.strftime("%Y/%m/%d/%H%MZ"))
    latest = path.join("latest")
    FileUtils.mkdir_p([snapshot, latest])
    errors = raw.select { |_, body| body.is_a?(Exception) }.transform_values(&:message)
    raw.except(*errors.keys).each do |name, body|
      file = "#{name}.#{extension(name)}"
      Zlib::GzipWriter.open(snapshot.join("#{file}.gz")) { |gz| gz.write(body) }
      File.write(latest.join(file), body)
    end
    # When each source last succeeded, carried across runs, for `bin/rails data:check`.
    health_file = latest.join("sources.json")
    health = health_file.exist? ? JSON.parse(health_file.read) : {}
    raw.except(*errors.keys).each_key { |name| health[name] = fetched_at.utc.iso8601 }
    File.write(health_file, JSON.pretty_generate(health.sort.to_h))
    manifest = { "fetchedAt" => fetched_at.utc.iso8601, "snapshot" => snapshot.relative_path_from(path).to_s, "errors" => errors }
    File.write(snapshot.join("manifest.json"), JSON.pretty_generate(manifest))
    File.write(latest.join("manifest.json"), JSON.pretty_generate(manifest))
    manifest
  end

  # The newest response for each source, and the manifest of the last fetch.
  def self.latest
    dir = path.join("latest")
    raw = dir.glob("*.{json,html}").reject { |p| %w[manifest.json sources.json].include?(p.basename.to_s) }
             .to_h { |p| [p.basename.to_s.sub(/\.(json|html)\z/, ""), p.read] }
    manifest = dir.join("manifest.json").exist? ? JSON.parse(dir.join("manifest.json").read) : {}
    [raw, manifest]
  end

  # When a source's latest copy was fetched, from the "fetchedAt" inside it, or nil.
  # File times can't be used, because git checkouts don't keep them.
  def self.fetched_at(name)
    file = path.join("latest", "#{name}.#{extension(name)}")
    at = file.exist? && (JSON.parse(file.read)["fetchedAt"] rescue nil)
    at ? Time.zone.parse(at) : nil
  end

  # Sources whose last success is older than allowed: { name => last success time or nil }.
  # Every source should succeed every hour.
  # The SFBOFS model only runs every 6 hours.
  STALE_AFTER = Hash.new(3.hours).merge("noaa-water-temp-9414290" => nil, # Golden Gate's sensor is offline
                                        "sfbofs-water-temp" => 9.hours)

  def self.stale_sources(now = Time.current)
    file = path.join("latest", "sources.json")
    health = file.exist? ? JSON.parse(file.read) : {}
    names = Feeds.fetch_raw_names + ["noaa-bay-currents"]
    names.each_with_object({}) do |name, out|
      limit = STALE_AFTER[name] or next
      # Before sources.json recorded a source, its file's own fetchedAt (bay.json has one).
      at = health[name] ? Time.zone.parse(health[name]) : fetched_at(name)
      out[name] = at if at.nil? || now - at > limit
    end
  end

  def self.extension(name) = name == "serc-embed" ? "html" : "json"
end
