# frozen_string_literal: true

# The API's v1/latest.json: everything the app shows, built from the data directory's latest
# raw responses. Sections that can't be built are left out and listed under "failed".
class LatestPayload
  def self.build(raw: nil, manifest: nil)
    raw, manifest = DataStore.latest if raw.nil?
    fetched_at = manifest["fetchedAt"] ? Time.zone.parse(manifest["fetchedAt"]) : Time.current
    sections = Feeds.normalize(raw, fetched_at)
    History.apply(sections.reject { |_, v| v.is_a?(Exception) }, History.read, fetched_at)
    failed = sections.select { |_, v| v.is_a?(Exception) }.map { |k, v| { "feed" => k, "error" => v.message } }

    payload = { "version" => 1, "generatedAt" => Time.current.utc.iso8601, "fetchedAt" => manifest["fetchedAt"],
                "location" => { "name" => "Aquatic Park, San Francisco", "lat" => 37.8065, "lon" => -122.4233,
                                "timeZone" => "America/Los_Angeles" } }
    sections.each { |k, v| payload[k] = v unless v.is_a?(Exception) }
    payload["failed"] = failed + manifest.fetch("errors", {}).map { |k, v| { "source" => k, "error" => v } }
    payload
  end
end
