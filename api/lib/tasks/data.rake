# frozen_string_literal: true

namespace :data do
  desc "Fetch every source and merge each source's points into sources/"
  task fetch: :environment do
    now = Time.current
    spotter = Sources::Spotter.start(now)
    raw = Sources::Fetch.fetch_raw(now)
    raw["noaa-bay-currents"] = (Sources::Fetch.fetch_bay(now) rescue $!)
    # Whatever the buoy has answered by now. The other sources never wait for it.
    Sources::Spotter.finish(spotter, now)
    # Each source is stored in its own folder, so they're merged in parallel.
    results = raw.to_h { |name, body| [name, Thread.new { Sources.record(name, body, now) }] }.transform_values(&:value)
    failed = results.select { |_, r| r.is_a?(Exception) }
    failed.each { |name, error| warn "#{name}: #{error.message}" }
    puts "Fetched #{results.size} sources#{" (#{failed.size} failed)" if failed.any?}"
  end

  desc "Fail if any source hasn't succeeded recently (so GitHub emails about a failed run)"
  task check: :environment do
    stale = Sources.stale
    if stale.any?
      stale.each { |name, at| warn "#{name}: last succeeded #{at ? "#{((Time.current - at) / 3600).round(1)} h ago" : "never"}" }
      abort "#{stale.size} source(s) are stale"
    end
    puts "All sources fresh"
  end

  desc "Rebuild sources/ from the snapshots in raw/, archived until December 2026 (needs a full checkout of the data branch)"
  task backfill: :environment do
    snapshots = Sources.path.glob("raw/*/*/*/*Z").sort
    snapshots.each do |dir|
      fetched_at = Sources.snapshot_time(dir)
      # Snapshots before December 2026 were gzipped; later ones are plain.
      dir.glob("*.{json,html,gz}").each do |f|
        name = f.basename.to_s.sub(/\.(json|html)(\.gz)?\z/, "")
        next if name == "manifest"
        body = f.extname == ".gz" ? Zlib::GzipReader.open(f, &:read) : f.read
        result = Sources.record(name, body, fetched_at)
        warn "#{dir.basename} #{name}: #{result.message}" if result.is_a?(Exception)
      end
    end
    puts "Merged #{snapshots.size} snapshots into #{Sources.dir}"
  end

  desc "Store the captured test responses (spec/fixtures) in DATA_PATH/sources, for building offline"
  task fake: :environment do
    fixtures = Rails.root.join("spec/fixtures")
    fetched_at = Time.zone.parse(JSON.parse(fixtures.join("manifest.json").read)["fetchedAt"])
    fixtures.glob("*.{json,html}").each do |f|
      name = f.basename.to_s.sub(/\.(json|html)\z/, "")
      Sources.record(name, f.read, fetched_at) unless name == "manifest"
    end
    puts "Wrote fake data into #{Sources.dir}"
  end
end
