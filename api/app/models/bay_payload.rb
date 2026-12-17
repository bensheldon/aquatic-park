# frozen_string_literal: true

# The API's v1/bay.json: each SF Bay current station with its slack and max events, from a day
# back to the end of the predictions, for the app's Bay map. Built from the stored points of
# noaa-bay-currents (see Sources), which carry the station's details on every event.
class BayPayload
  PAST = 1.day

  def self.build(events: nil, summary: nil)
    summary ||= Sources.summary
    now = summary["fetchedAt"] ? Time.zone.parse(summary["fetchedAt"]) : Time.current
    events ||= Sources.read("noaa-bay-currents", from: now - PAST)["events"]
    from = (now - PAST).utc.iso8601
    stations = Array(events).select { _1["t"] >= from }.group_by { _1["station"] }.map do |id, points|
      details = points.last
      { "id" => id, "name" => details["name"], "lat" => details["lat"], "lon" => details["lon"], "bin" => details["bin"],
        "floodDir" => details["floodDir"], "ebbDir" => details["ebbDir"],
        "events" => points.sort_by { _1["t"] }.map { _1.slice("t", "type", "v") } }
    end
    fetched = Array(events).filter_map { _1["issued"] }.max
    { "version" => 1, "fetchedAt" => fetched, "stations" => stations.sort_by { _1["id"] } }
  end
end
