# frozen_string_literal: true

# The National Weather Service's marine alerts for the water around Aquatic Park, such as a Small Craft
# Advisory. Each fetch stores one point: every alert in the response, or an empty list when there are
# none. So "no alerts" is stored, and a failed fetch stores nothing.
module Sources
  module MarineAlerts
    NAME = "nws-marine-alerts"
    # San Francisco Bay north of the Bay Bridge, with San Pablo and Suisun Bays. It's the zone that
    # api.weather.gov gives for Aquatic Park (/zones?type=marine&point=37.8085,-122.4245).
    ZONE = "PZZ530"
    URL = "https://api.weather.gov/alerts/active?zone=#{ZONE}"
    # The only alert in v1/latest.json. The others are just stored.
    ADVISORY = "Small Craft Advisory"
    # The warnings for stronger wind, which take an advisory's place.
    STRONGER = ["Gale Warning", "Storm Warning", "Hurricane Force Wind Warning"].freeze

    module_function

    def parse(body, fetched_at)
      # "features" is missing from the service's error messages, so those count as a failed fetch.
      alerts = JSON.parse(body).fetch("features").map { _1.fetch("properties") }
                   .select { _1["status"] == "Actual" && _1["messageType"] != "Cancel" }
                   .map { alert(_1) }.sort_by { [_1["starts"], _1["id"]] }
      { "alerts" => Parse.mark([{ "t" => Fetch.iso(fetched_at), "alerts" => alerts }], "forecast") }
    end

    def alert(properties)
      time = ->(key) { properties[key]&.then { Fetch.iso(Time.iso8601(_1)) } }
      # "expires" is when this message is due to be replaced. It can be before or after the alert "ends".
      { "id" => id(properties), "event" => properties.fetch("event"), "issued" => time.("sent"),
        "starts" => time.("onset") || time.("effective"), "ends" => time.("ends"), "expires" => time.("expires") }.compact
    end

    # Each update is a new message with a new ID. Its VTEC code, "/O.CON.KMTR.SC.Y.0157.…/", has the office,
    # type and number that stay the same. A statement has no code.
    def id(properties)
      properties.dig("parameters", "VTEC", 0).to_s[/\A\/\w\.\w+\.(\w+\.\w+\.\w+\.\d+)\./, 1] || properties.fetch("id")
    end

    # The small craft advisories that were in effect after `from`, or are now or later, from the stored
    # fetches. One stops where a stronger warning starts.
    def advisories(fetches, from)
      stronger = spans(fetches, STRONGER)
      spans(fetches, [ADVISORY]).flat_map { |advisory| stronger.reduce([advisory]) { |parts, warning| parts.flat_map { without(_1, warning) } } }
                                .select { _1["ends"] > from }.sort_by { [_1["starts"], _1["ends"]] }
    end

    # What's left of an alert before and after a warning.
    def without(alert, warning)
      [alert.merge("ends" => [alert["ends"], warning["starts"]].min), alert.merge("starts" => [alert["starts"], warning["ends"]].max)]
        .select { _1["starts"] < _1["ends"] }
    end

    # When each of these alerts starts and ends.
    def spans(fetches, events)
      times = fetches.map { _1["t"] }
      copies = fetches.flat_map { |f| f["alerts"].map { _1.merge("fetched" => f["t"]) } }
                      .select { events.include?(_1["event"]) && _1["ends"] }.group_by { _1["id"] }.values
      copies.filter_map do |alert|
        last = alert.last
        # An alert that a later fetch didn't have was over by then, or canceled.
        ends = [last["ends"], times.find { _1 > last["fetched"] }].compact.min
        starts = starts(alert)
        last.slice("event", "issued").merge("starts" => starts, "ends" => ends) if starts < ends
      end
    end

    # Once an alert is in effect, each update says it starts when the update was issued. So this is the
    # start that was last planned, or the first update that said it was in effect, if that was earlier.
    def starts(copies)
      underway, planned = copies.partition { _1["starts"] <= _1["issued"] }
      [planned.last, underway.first].compact.map { _1["starts"] }.min
    end
  end
end
