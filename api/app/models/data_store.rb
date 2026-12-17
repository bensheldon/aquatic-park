# frozen_string_literal: true

# Raw source responses in the data directory, a checkout of the `data` branch (see bin/data).
#
#   raw/YYYY/MM/DD/HHMMZ/<source>.json      one snapshot per fetch, kept forever. Plain, not
#                                           gzipped, so git can store each as a small difference
#                                           from the similar snapshot an hour before.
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
      File.write(snapshot.join(file), body)
      File.write(latest.join(file), body)
    end
    manifest = { "fetchedAt" => fetched_at.utc.iso8601, "snapshot" => snapshot.relative_path_from(path).to_s, "errors" => errors }
    File.write(snapshot.join("manifest.json"), JSON.pretty_generate(manifest))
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
