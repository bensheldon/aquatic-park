# frozen_string_literal: true

namespace :data do
  desc "Fetch every third-party feed and write the raw responses to the data directory"
  task fetch: :environment do
    now = Time.current
    raw = Feeds.fetch_raw(now)
    raw["noaa-bay-currents"] = (Feeds.fetch_bay(now) rescue $!)
    manifest = DataStore.write(raw, now)
    # Each source's stored series, merged in parallel: one file per source, so they don't touch.
    raw.reject { |name, body| body.is_a?(Exception) || name == "noaa-bay-currents" }
       .map { |name, body| Thread.new { Series.update(name, body, now) rescue warn("#{name} series: #{$!.message}") } }
       .each(&:join)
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

  desc "Rebuild sources/ from every snapshot in raw/ (needs a full checkout of the data branch, not the sparse one)"
  task backfill: :environment do
    snapshots = DataStore.path.glob("raw/*/*/*/*Z").sort
    snapshots.each do |dir|
      fetched_at = Time.strptime(dir.relative_path_from(DataStore.path.join("raw")).to_s, "%Y/%m/%d/%H%MZ").utc
      dir.glob("*.gz").each do |gz|
        name = gz.basename.to_s.sub(/\.(json|html)\.gz\z/, "")
        next if name == "noaa-bay-currents"
        Series.update(name, Zlib::GzipReader.open(gz, &:read), fetched_at) rescue warn("#{dir.basename} #{name}: #{$!.message}")
      end
    end
    puts "Merged #{snapshots.size} snapshots into #{Series.dir}"
  end

  desc "Copy the captured test responses (spec/fixtures) into DATA_PATH/latest, for building offline"
  task fake: :environment do
    dir = DataStore.path.join("latest")
    FileUtils.mkdir_p(dir)
    FileUtils.cp(Rails.root.glob("spec/fixtures/*"), dir)
    fetched_at = Time.zone.parse(JSON.parse(dir.join("manifest.json").read)["fetchedAt"])
    DataStore.latest.first.each { |name, body| Series.update(name, body, fetched_at) unless name == "noaa-bay-currents" }
    puts "Wrote fake data into #{dir}"
  end
end
