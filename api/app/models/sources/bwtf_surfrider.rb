# frozen_string_literal: true

# Surfrider's bacteria samples, from its San Francisco dashboard, which gives only the newest one. A
# stored sample has "t", the day it was taken, its value, and these times, as far as we know them:
#
#   sampledAt    when it was taken, as Surfrider gives it
#   firstSeenAt  our first fetch that had the result, so it was reported by then. The dashboard doesn't
#                say when a result was reported.
#   notSeenAt    with firstSeenAt: the last successful fetch before that, which didn't have it
#   publishedAt  when Surfrider published it, in its own words. Only backfilled results have it
#                (see WaterTestBackfill).
#   correctedAt  the last time a fetch had a different value from the stored one; the times above
#                stay the first result's
module Sources
  module BwtfSurfrider
    NAME = "bwtf-surfrider"
    TIMES = %w[publishedAt firstSeenAt notSeenAt correctedAt].freeze

    module_function

    def parse(body)
      sr = JSON.parse(body)
      site = sr["sites"]&.find { |s| s["key"] == Fetch::BEACH } or return { "samples" => [] }
      { "samples" => [{ "t" => site["date"], "sampledAt" => sampled_at(site["date"], site["time"]), "value" => site["value"],
                        "over" => site["over"], "caution" => site["caution"], "stale" => site["stale"],
                        "limit" => sr["limit"], "cautionAt" => sr["caution"], "kind" => "measured" }.compact] }
    end

    # Surfrider's times are San Francisco's.
    def sampled_at(date, time)
      Fetch.iso(Time.find_zone!("America/Los_Angeles").strptime("#{date} #{time}", "%Y-%m-%d %H:%M"))
    rescue ArgumentError
      nil
    end

    # A fetched sample with the times to store. `last_fetch` is the last successful fetch before this
    # one: without one, the result was there before we started looking, so when we saw it says nothing.
    def with_times(sample, stored, fetched_at, last_fetch)
      if stored
        times = stored.slice(*TIMES)
        times["correctedAt"] = fetched_at if sample["value"] != stored["value"]
        sampled(sample, sample["sampledAt"] || stored["sampledAt"]).merge(times)
      elsif last_fetch
        sample.merge("firstSeenAt" => fetched_at, "notSeenAt" => last_fetch)
      else
        sample
      end
    end

    def sampled(sample, at) = { "t" => sample["t"], "sampledAt" => at }.compact.merge(sample)
  end
end
