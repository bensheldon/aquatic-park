# frozen_string_literal: true

namespace :data do
  desc "Fetch every third-party feed and write the raw responses to the data directory"
  task fetch: :environment do
    now = Time.current
    raw = Feeds.fetch_raw(now)
    raw["noaa-bay-currents"] = (Feeds.fetch_bay(now) rescue $!)
    manifest = DataStore.write(raw, now)
    # Keep the past part of each series, which the sources drop (see History).
    raw_latest, _ = DataStore.latest
    sections = Feeds.normalize(raw_latest, now).reject { |_, v| v.is_a?(Exception) }
    History.record(sections, now)
    manifest["errors"].each { |name, message| warn "#{name}: #{message}" }
    puts "Fetched into #{DataStore.path.join(manifest["snapshot"])}#{" (#{manifest["errors"].size} failed)" if manifest["errors"].any?}"
  end

  desc "Fail if any source hasn't succeeded recently (so GitHub emails about a failed run)"
  task check: :environment do
    stale = DataStore.stale_sources
    if stale.any?
      stale.each { |name, at| warn "#{name}: last succeeded #{at ? "#{((Time.current - at) / 3600).round(1)} h ago" : "never"}" }
      abort "#{stale.size} source(s) are stale"
    end
    puts "All sources fresh"
  end

  desc "Copy the captured test responses (spec/fixtures) into DATA_PATH/latest, for building offline"
  task fake: :environment do
    dir = DataStore.path.join("latest")
    FileUtils.mkdir_p(dir)
    FileUtils.cp(Rails.root.glob("spec/fixtures/*"), dir)
    puts "Wrote fake data into #{dir}"
  end
end
