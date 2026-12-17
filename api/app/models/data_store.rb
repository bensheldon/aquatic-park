# frozen_string_literal: true

# The newest response from each source, in the data directory, a checkout of the `data` branch
# (see bin/data). The data itself is kept in sources/ (see Sources).
#
#   latest/<source>.json                    the newest good response for each source
#   latest/manifest.json                    when the last fetch ran, which sources failed
#   raw/YYYY/MM/DD/HHMMZ/<source>.json      snapshots until December 2026, no longer written
#                                           (data:backfill can still read them)
class DataStore
  def self.path = Rails.configuration.data_path

  # Writes one fetch to latest/. A failed source (an Exception) keeps its previous file.
  def self.write(raw, fetched_at)
    latest = path.join("latest")
    FileUtils.mkdir_p(latest)
    errors = raw.select { |_, body| body.is_a?(Exception) }.transform_values(&:message)
    raw.except(*errors.keys).each { |name, body| File.write(latest.join("#{name}.#{extension(name)}"), body) }
    manifest = { "fetchedAt" => fetched_at.utc.iso8601, "errors" => errors }
    File.write(latest.join("manifest.json"), JSON.pretty_generate(manifest))
    manifest
  end

  # The newest response for each source, and the manifest of the last fetch.
  def self.latest
    dir = path.join("latest")
    raw = dir.glob("*.{json,html}").reject { |p| p.basename.to_s == "manifest.json" }
             .to_h { |p| [p.basename.to_s.sub(/\.(json|html)\z/, ""), p.read] }
    manifest = dir.join("manifest.json").exist? ? JSON.parse(dir.join("manifest.json").read) : {}
    [raw, manifest]
  end

  # When a raw/YYYY/MM/DD/HHMMZ snapshot was fetched. The folder name is in UTC (the Z).
  def self.snapshot_time(dir)
    Time.strptime("#{dir.relative_path_from(path.join("raw"))} UTC", "%Y/%m/%d/%H%MZ %Z").utc
  end

  def self.extension(name) = name == "serc-embed" ? "html" : "json"
end
