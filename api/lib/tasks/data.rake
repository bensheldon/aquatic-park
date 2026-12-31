# frozen_string_literal: true

namespace :data do
  desc "Fetch every source and merge each source's points into sources/"
  task fetch: :environment do
    now = Time.current
    raw = Sources::Fetch.fetch_raw(now)
    raw["noaa-bay-currents"] = (Sources::Fetch.fetch_bay(now) rescue $!)
    # Each source is stored in its own folder, so they're merged in parallel.
    results = raw.to_h { |name, body| [name, Thread.new { Sources.record(name, body, now) }] }.transform_values(&:value)
    failed = results.select { |_, r| r.is_a?(Exception) }
    failed.each { |name, error| warn "#{name}: #{error.message}" }
    puts "Fetched #{results.size} sources#{" (#{failed.size} failed)" if failed.any?}"
  end

  desc "Fail if the currents, tides or weather have nothing stored, so an empty website is never published"
  task present: :environment do
    # In a new repository or fork the data branch has no commits yet, and git exits with 1. Any other
    # failure, such as a data folder that isn't a checkout, isn't taken as new.
    system("git", "-C", Sources.path.to_s, "rev-parse", "--verify", "--quiet", "HEAD", out: File::NULL)
    if $?.exitstatus == 1
      puts "The data branch is new, so there's nothing to check"
      next
    end
    missing = Sources.missing
    abort "Nothing is stored for #{missing.join(", ")}, so the website won't be published" if missing.any?
  end

  desc "Fail if any source hasn't succeeded recently (so GitHub emails about a failed run)"
  task check: :environment do
    stale = Sources.stale
    stale.each { |name, at| warn "#{name}: last succeeded #{at ? "#{((Time.current - at) / 3600).round(1)} h ago" : "never"}" }
    old_status = Sources.old_beach_status
    warn "bwtf-replay: the newest beach status day is #{old_status}, before yesterday" if old_status
    problems = [("#{stale.size} source(s) are stale" if stale.any?), ("the beach status is old" if old_status)].compact
    abort problems.join(", ") if problems.any?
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

  desc "Fill in when water tests were taken and reported, and add older results. A dry run unless APPLY=1 " \
       "(needs DATA_PATH to be a clone of the data branch with its whole history)"
  task backfill_water_tests: :environment do
    city = Sources::Fetch.get(Sources::Fetch.datasf_url(50_000))
    apply = ENV["APPLY"] == "1"
    result = Sources::WaterTestBackfill.run(city, Time.current, apply: apply)
    result[:changes].each do |source, before, after|
      times = after.reject { |key, value| before && before[key] == value }.except("t", "kind")
      puts "#{before ? "change" : "add   "} #{source} #{after["t"]} #{JSON.generate(times)}"
    end
    puts "Not added, the city has two values for the day: #{result[:conflicting].join(", ")}" if result[:conflicting].any?
    puts "#{result[:changes].size} changes. #{apply ? "Wrote them to #{Sources.dir}" : "Dry run: nothing was written"}"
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
