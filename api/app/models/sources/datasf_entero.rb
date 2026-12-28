# frozen_string_literal: true

# The city's bacteria samples, from DataSF. A stored sample has "t", the day it was taken (DataSF gives
# no time of day), its value, and when the result was reported, as far as we know:
#
#   addedAt      when DataSF added the result, in its own words (the row's ":created_at")
#   firstSeenAt  only without addedAt: our first fetch that had the result, so it was reported by then
#   notSeenAt    with firstSeenAt: the last successful fetch before that, which didn't have it
#   correctedAt  the last time a fetch had a different value from the stored one; the times above
#                stay the first result's
#
# A sample without any of these was reported at an unknown time.
module Sources
  module DatasfEntero
    NAME = "datasf-entero"
    TIMES = %w[addedAt firstSeenAt notSeenAt correctedAt].freeze

    module_function

    # One sample per day. A day can have several rows; the newest row's value wins.
    def parse(body, fetched_at)
      days = JSON.parse(body).group_by { _1["sample_date"].to_s[0, 10] }
      # Reloading the dataset gives every row the same time, which says nothing about the results.
      # DataSF adds each day's results separately, so a time that several days share is a reload's.
      shared = days.values.flat_map { |rows| rows.map { _1[":created_at"] }.uniq }.tally.select { |_, n| n > 1 }
      samples = days.map do |day, rows|
        rows = rows.sort_by { [_1[":created_at"].to_s, _1["uniqueid"].to_s] }
        value = rows.last["data"].to_s
        created = rows.first[":created_at"]
        { "t" => day, "value" => value,
          "over" => !value.start_with?("<") && value.delete("^0-9.").to_f > Fetch::ENTERO_LIMIT,
          "kind" => "measured", "addedAt" => (added_at(created, day, fetched_at) unless shared.key?(created)) }.compact
      end
      { "samples" => samples }
    end

    # DataSF's time, unless it's missing, unreadable, or before the sample or after the fetch.
    def added_at(created, day, fetched_at)
      time = Time.iso8601(created.to_s)
      Fetch.iso(time) if time <= fetched_at && Fetch.iso(time) >= day
    rescue ArgumentError
      nil
    end

    # A fetched sample with the times to store. `last_fetch` is the last successful fetch before this one.
    def with_times(sample, stored, fetched_at, last_fetch)
      if stored
        times = stored.slice(*TIMES)
        times["correctedAt"] = fetched_at if sample["value"] != stored["value"]
        sample.except(*TIMES).merge(times)
      elsif sample["addedAt"] || last_fetch.nil?
        sample
      else
        sample.merge("firstSeenAt" => fetched_at, "notSeenAt" => last_fetch)
      end
    end
  end
end
