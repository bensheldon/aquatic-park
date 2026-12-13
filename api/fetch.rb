#!/usr/bin/env ruby
# frozen_string_literal: true

# Fetches every third-party feed and stores the raw responses in a data directory (the `data`
# branch checkout):
#
#   raw/YYYY/MM/DD/HHMMZ/<source>.json.gz   one snapshot per run, gzipped, kept forever
#   raw/YYYY/MM/DD/HHMMZ/manifest.json      when it ran, which sources failed
#   latest/<source>.json                    the newest good response for each source
#   latest/manifest.json
#
# A failed source keeps its previous file in latest/. Usage: ruby api/fetch.rb DATA_DIR

require "fileutils"
require "zlib"
require_relative "lib/feeds"

dir = ARGV.fetch(0) { abort "usage: fetch.rb DATA_DIR" }
now = Time.now.utc
snapshot = File.join(dir, "raw", now.strftime("%Y/%m/%d/%H%MZ"))
latest = File.join(dir, "latest")
FileUtils.mkdir_p([snapshot, latest])

raw = Feeds.fetch_raw(now)
errors = {}
raw.each do |name, body|
  if body.is_a?(Exception)
    errors[name] = body.message
    warn "#{name}: #{body.message}"
    next
  end
  ext = name == "serc-embed" ? "html" : "json"
  Zlib::GzipWriter.open(File.join(snapshot, "#{name}.#{ext}.gz")) { |gz| gz.write(body) }
  File.write(File.join(latest, "#{name}.#{ext}"), body)
end
manifest = { "fetchedAt" => Feeds.iso(now), "snapshot" => snapshot.delete_prefix("#{dir}/"), "errors" => errors }
File.write(File.join(snapshot, "manifest.json"), JSON.pretty_generate(manifest))
File.write(File.join(latest, "manifest.json"), JSON.pretty_generate(manifest))
puts "fetched #{raw.size - errors.size}/#{raw.size} sources into #{snapshot}"
exit(errors.size == raw.size ? 1 : 0)
