# frozen_string_literal: true

# Fills in when stored water test results were taken and reported, and adds older results.
# Each source gets its own fields (see DatasfEntero and BwtfSurfrider). What isn't known stays empty.
# Needs a checkout of the data branch with its whole history, and can run again safely.
module Sources
  module WaterTestBackfill
    # Surfrider's results since February 2026: the day and time sampled, the value and when it was
    # published. They're from the data that its page for Aquatic Park,
    # https://bwtf.surfrider.org/report/76/9006, loaded on December 28, 2026. The page doesn't show the
    # times. Where we were already fetching, each publication falls between our last fetch without the
    # result and the first with it. "<10" is 10.0, as on the dashboard.
    SURFRIDER = [
      ["2026-02-16", 20.0, "2026-02-16T23:20:00Z", "2026-02-18T01:00:29Z"],
      ["2026-02-17", 31.0, "2026-02-17T21:00:00Z", "2026-02-19T00:10:38Z"],
      ["2026-02-19", 10.0, "2026-02-19T14:55:00Z", "2026-02-20T17:15:47Z"],
      ["2026-02-26", 10.0, "2026-02-27T02:00:00Z", "2026-02-28T02:32:24Z"],
      ["2026-03-12", 10.0, "2026-03-12T23:45:00Z", "2026-03-14T02:27:08Z"],
      ["2026-03-26", 10.0, "2026-03-26T23:15:00Z", "2026-03-28T02:36:40Z"],
      ["2026-04-09", 10.0, "2026-04-09T22:30:00Z", "2026-04-11T00:01:13Z"],
      ["2026-04-12", 30.0, "2026-04-12T13:25:00Z", "2026-04-13T16:46:36Z"],
      ["2026-04-21", 10.0, "2026-04-21T17:45:00Z", "2026-04-22T19:19:44Z"],
      ["2026-04-23", 10.0, "2026-04-24T00:00:00Z", "2026-04-25T01:23:50Z"],
      ["2026-05-14", 10.0, "2026-05-14T21:00:00Z", "2026-05-16T03:02:39Z"],
      ["2026-05-28", 10.0, "2026-05-28T19:15:00Z", "2026-05-30T00:35:20Z"],
      ["2026-06-11", 10.0, "2026-06-12T01:10:00Z", "2026-06-13T02:31:11Z"],
      ["2026-06-26", 10.0, "2026-06-27T02:50:00Z", "2026-06-27T05:15:49Z"],
      ["2026-07-09", 10.0, "2026-07-09T23:15:00Z", "2026-07-11T02:43:06Z"],
      ["2026-07-23", 10.0, "2026-07-24T00:15:00Z", "2026-07-25T00:08:45Z"],
      ["2026-08-13", 10.0, "2026-08-14T01:30:00Z", "2026-08-15T02:38:33Z"],
      ["2026-08-28", 10.0, "2026-08-28T23:00:00Z", "2026-08-29T03:54:46Z"],
      ["2026-09-10", 10.0, "2026-09-11T00:40:00Z", "2026-09-12T04:20:39Z"],
      ["2026-09-24", 20.0, "2026-09-25T01:30:00Z", "2026-09-26T04:00:06Z"],
      ["2026-10-08", 10.0, "2026-10-08T22:45:00Z", "2026-10-10T03:21:46Z"],
      ["2026-10-22", 183.0, "2026-10-23T01:00:00Z", "2026-10-24T01:13:19Z"],
      ["2026-11-12", 10.0, "2026-11-12T22:00:00Z", "2026-11-14T03:32:34Z"],
      ["2026-11-13", 160.0, "2026-11-13T22:53:00Z", "2026-11-15T03:08:17Z"],
      ["2026-11-18", 246.0, "2026-11-19T00:00:00Z", "2026-11-20T02:16:36Z"],
      ["2026-11-19", 31.0, "2026-11-20T04:35:00Z", "2026-11-21T05:07:33Z"],
      ["2026-11-26", 20.0, "2026-11-26T20:20:00Z", "2026-11-27T23:14:25Z"],
      ["2026-12-24", 10.0, "2026-12-24T23:30:00Z", "2026-12-26T00:37:22Z"],
      ["2026-12-26", 384.0, "2026-12-26T20:30:00Z", "2026-12-27T22:55:43Z"]
    ].to_h { |day, value, sampled, published| [day, { "value" => value, "sampledAt" => sampled, "publishedAt" => published }] }.freeze
    # The dashboard's limits, which it gives with each result: over the first, or from the second up to it.
    SURFRIDER_LIMIT = 104
    SURFRIDER_CAUTION = 36

    module_function

    # `city` is DataSF's response with every result. Returns the changes, as [source, before, after], and
    # the city days it left out because they're `conflicting`: their rows have different values, and
    # nothing says which is right.
    def run(city, now, apply: false)
      raise "#{Sources.path} doesn't have the data branch's whole history" unless git("rev-parse", "--is-shallow-repository").strip == "false"
      city_changes, conflicting = city_changes(city, now)
      changes = city_changes + surfrider_changes
      changes.group_by { |source, _, after| [source, Sources.month_of(after)] }.each { |(source, month), list| write(source, month, list.map(&:last)) } if apply
      { changes: changes, conflicting: conflicting }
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
      added = missing.except(*conflicting).values.map { [name, nil, _1] }
      [changes.reject { |_, before, after| before == after } + added.sort_by { _1.last["t"] }, conflicting.sort]
    end

    def surfrider_changes
      name = BwtfSurfrider::NAME
      seen = history(name)
      stored = stored(name)
      changes = stored.filter_map do |day, sample|
        known = SURFRIDER.fetch(day, {}).merge(seen.fetch(day, {})) { |_, page, _| page }
        after = BwtfSurfrider.sampled(sample, known["sampledAt"]).merge(known.slice(*BwtfSurfrider::TIMES)) { |_, old, _| old }
        [name, sample, after] unless after == sample
      end
      changes + SURFRIDER.except(*stored.keys).map { |day, result| [name, nil, surfrider_sample(day, result)] }
    end

    # An older result as the dashboard gave it, except that we never saw it there: no firstSeenAt.
    def surfrider_sample(day, result)
      value = result["value"]
      { "t" => day, "sampledAt" => result["sampledAt"], "value" => value, "over" => value > SURFRIDER_LIMIT,
        "caution" => value.between?(SURFRIDER_CAUTION, SURFRIDER_LIMIT), "stale" => true, "limit" => SURFRIDER_LIMIT,
        "cautionAt" => SURFRIDER_CAUTION, "kind" => "measured", "publishedAt" => result["publishedAt"] }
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
