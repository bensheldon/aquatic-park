# frozen_string_literal: true

namespace :data do
  desc "Fetch every source: archive the raw responses and merge each source's points into sources/"
  task fetch: :environment do
    now = Time.current
    raw = Sources::Fetch.fetch_raw(now)
    raw["noaa-bay-currents"] = (Sources::Fetch.fetch_bay(now) rescue $!)
    manifest = DataStore.write(raw, now)
    # Each source is stored in its own folder, so they're merged in parallel.
    raw.map { |name, body| Thread.new { Sources.record(name, body, now) rescue warn("#{name}: #{$!.message}") } }.each(&:join)
    FileUtils.rm_f(DataStore.path.join("latest/sources.json")) # replaced by sources/<source>/status.json
    manifest["errors"].each { |name, message| warn "#{name}: #{message}" }
    puts "Fetched into #{DataStore.path.join(manifest["snapshot"])}#{" (#{manifest["errors"].size} failed)" if manifest["errors"].any?}"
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

  desc "Rebuild sources/ from every snapshot in raw/ (needs a full checkout of the data branch, not the sparse one)"
  task backfill: :environment do
    snapshots = DataStore.path.glob("raw/*/*/*/*Z").sort
    snapshots.each do |dir|
      fetched_at = Time.strptime(dir.relative_path_from(DataStore.path.join("raw")).to_s, "%Y/%m/%d/%H%MZ").utc
      # Snapshots before December 2026 were gzipped; later ones are plain.
      dir.glob("*.{json,html,gz}").each do |f|
        name = f.basename.to_s.sub(/\.(json|html)(\.gz)?\z/, "")
        next if name == "manifest"
        body = f.extname == ".gz" ? Zlib::GzipReader.open(f, &:read) : f.read
        Sources.record(name, body, fetched_at) rescue warn("#{dir.basename} #{name}: #{$!.message}")
      end
    end
    puts "Merged #{snapshots.size} snapshots into #{Sources.dir}"
  end

  desc "Copy the captured test responses (spec/fixtures) into DATA_PATH/latest, for building offline"
  task fake: :environment do
    dir = DataStore.path.join("latest")
    FileUtils.mkdir_p(dir)
    FileUtils.cp(Rails.root.glob("spec/fixtures/*"), dir)
    fetched_at = Time.zone.parse(JSON.parse(dir.join("manifest.json").read)["fetchedAt"])
    DataStore.latest.first.each { |name, body| Sources.record(name, body, fetched_at) }
    puts "Wrote fake data into #{dir}"
  end
end
