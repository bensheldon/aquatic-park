# frozen_string_literal: true

# Fills in when stored water test results were taken and reported, and adds the city's older results.
# Each source gets its own fields (see DatasfEntero and BwtfSurfrider). What isn't known stays empty.
# Needs a checkout of the data branch with its whole history, and can run again safely.
module Sources
  module WaterTestBackfill
    # When Surfrider's stored results were sampled and published, from the data that its page for Aquatic
    # Park, https://bwtf.surfrider.org/report/76/9006, loaded on December 28, 2026. The page doesn't
    # show these times. Each publication falls between our last fetch without the result and the first with it.
    SURFRIDER = {
      "2026-11-26" => { "sampledAt" => "2026-11-26T20:20:00Z", "publishedAt" => "2026-11-27T23:14:25Z" },
      "2026-12-24" => { "sampledAt" => "2026-12-24T23:30:00Z", "publishedAt" => "2026-12-26T00:37:22Z" },
      "2026-12-26" => { "sampledAt" => "2026-12-26T20:30:00Z", "publishedAt" => "2026-12-27T22:55:43Z" }
    }.freeze

    module_function

    # `city` is DataSF's response with every result. Returns the changes, as [source, before, after], and
    # the city days it left out: `published`, which v1/latest.json would show, and `conflicting`, which
    # have rows with different values and nothing to say which is right.
    def run(city, now, apply: false)
      raise "#{Sources.path} doesn't have the data branch's whole history" unless git("rev-parse", "--is-shallow-repository").strip == "false"
      city_changes, left_out = city_changes(city, now)
      changes = city_changes + surfrider_changes
      changes.group_by { |source, _, after| [source, Sources.month_of(after)] }.each { |(source, month), list| write(source, month, list.map(&:last)) } if apply
      { changes: changes, **left_out }
    end

    def city_changes(body, now)
      name = DatasfEntero::NAME
      stored = stored(name)
      seen = history(name)
      dataset = DatasfEntero.parse(body, now)["samples"].index_by { _1["t"] }
      changes = stored.map do |day, sample|
        first = seen.fetch(day, {})
        added = sample["addedAt"] || dataset.dig(day, "addedAt")
        # A row added after we had already seen the result was added again.
        added = nil if first["firstSeenAt"] && added && added > first["firstSeenAt"]
        times = added ? first.slice("correctedAt").merge("addedAt" => added) : first.slice(*DatasfEntero::TIMES)
        kept = added ? sample.except("firstSeenAt", "notSeenAt") : sample
        [name, sample, kept.merge(times) { |_, old, _| old }]
      end

      missing = dataset.except(*stored.keys)
      conflicting = JSON.parse(body).group_by { _1["sample_date"].to_s[0, 10] }.select { |_, rows| rows.map { _1["data"] }.uniq.size > 1 }.keys & missing.keys
      published = missing.keys.select { |day| published?(day, stored.keys, now) } - conflicting
      added = missing.except(*conflicting, *published).values.map { [name, nil, _1] }
      [changes.reject { |_, before, after| before == after } + added.sort_by { _1.last["t"] }, { published: published.sort, conflicting: conflicting.sort }]
    end

    def surfrider_changes
      name = BwtfSurfrider::NAME
      seen = history(name)
      stored(name).filter_map do |day, sample|
        known = SURFRIDER.fetch(day, {}).merge(seen.fetch(day, {})) { |_, page, _| page }
        after = BwtfSurfrider.sampled(sample, known["sampledAt"]).merge(known.slice(*BwtfSurfrider::TIMES)) { |_, old, _| old }
        [name, sample, after] unless after == sample
      end
    end

    # Whether adding a city result from this day would change v1/latest.json.
    def published?(day, stored_days, now)
      day[0, 7] >= (now - LatestPayload::QUALITY_PAST).utc.strftime("%Y-%m") && stored_days.count { _1 > day } < LatestPayload::CITY_SAMPLES
    end

    # What the data branch's history says about each day's result: { day => { "firstSeenAt" => … } }.
    # Results that the earliest fetch already had get no firstSeenAt.
    def history(source)
      found = {}
      values = {}
      last = nil
      (snapshots(source) + commits(source)).sort_by(&:first).each do |at, samples|
        samples.each do |sample|
          day = sample["t"]
          found[day] ||= last ? { "firstSeenAt" => at, "notSeenAt" => last } : {}
          found[day]["sampledAt"] ||= sample["sampledAt"] if sample["sampledAt"]
          found[day]["correctedAt"] = at if values.key?(day) && values[day] != sample["value"]
          values[day] = sample["value"]
        end
        last = at
      end
      found
    end

    # The hourly responses in raw/, archived until December 17, 2026: [[time, samples]].
    def snapshots(source)
      git("ls-tree", "-r", "--name-only", "HEAD", "raw/").lines(chomp: true).select { File.basename(_1) == "#{source}.json" }.filter_map do |file|
        at = Sources.snapshot_time(Sources.path.join(file).dirname)
        [Fetch.iso(at), Parse.parse(source, git("show", "HEAD:#{file}"), at)["samples"]]
      rescue JSON::ParserError
        nil
      end
    end

    # What was stored at each commit that changed the source's samples, and at the commit before it, whose
    # fetch is the last one without the change: [[time, samples]].
    def commits(source)
      folder = "sources/#{source}"
      hashes = git("log", "--format=%H %P", "--", ":(glob)#{folder}/*.jsonl").split
      hashes.uniq.filter_map do |commit|
        files = git("ls-tree", "-r", "--name-only", commit, "#{folder}/").lines(chomp: true)
        next unless files.include?("#{folder}/status.json")
        at = JSON.parse(git("show", "#{commit}:#{folder}/status.json"))["lastSuccess"] or next
        [at, files.grep(/\.jsonl\z/).flat_map { |file| git("show", "#{commit}:#{file}").lines.map { |line| JSON.parse(line) } }]
      end
    end

    def stored(source) = Array(Sources.read(source, from: Time.utc(2000))["samples"]).index_by { _1["t"] }

    def write(source, month, samples)
      file = Sources.folder(source).join("#{month}.jsonl")
      series = file.exist? ? Sources.read_month(file) : {}
      series["samples"] = Array(series["samples"]).index_by { _1["t"] }.merge(samples.index_by { _1["t"] }).values.sort_by { _1["t"] }
      Sources.write_month(file, series)
    end

    def git(*args)
      out = IO.popen(["git", "-C", Sources.path.to_s, *args], &:read)
      raise "git #{args.first} failed in #{Sources.path}" unless $?.success?
      out
    end
  end
end
