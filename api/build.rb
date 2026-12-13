#!/usr/bin/env ruby
# frozen_string_literal: true

# Builds the website (the published API) from the data directory's latest/ raw responses:
#
#   v1/latest.json   everything the app needs, one request
#   index.html
#
# Usage: ruby api/build.rb DATA_DIR SITE_DIR

require "fileutils"
require_relative "lib/feeds"

data, site = ARGV
abort "usage: build.rb DATA_DIR SITE_DIR" unless data && site
latest_dir = File.join(data, "latest")
raw = Dir.glob(File.join(latest_dir, "*.{json,html}")).reject { |p| p.end_with?("manifest.json") }
         .to_h { |p| [File.basename(p).sub(/\.(json|html)\z/, ""), File.read(p)] }
manifest = JSON.parse(File.read(File.join(latest_dir, "manifest.json")))
fetched_at = Time.parse(manifest["fetchedAt"])

sections = Feeds.normalize(raw, fetched_at)
failed = sections.select { |_, v| v.is_a?(Exception) }.map { |k, v| { "feed" => k, "error" => v.message } }
failed.each { |f| warn "#{f["feed"]}: #{f["error"]}" }

latest = { "version" => 1, "generatedAt" => Feeds.iso(Time.now.utc), "fetchedAt" => manifest["fetchedAt"],
           "location" => { "name" => "Aquatic Park, San Francisco", "lat" => 37.8065, "lon" => -122.4233, "timeZone" => "America/Los_Angeles" } }
sections.each { |k, v| latest[k] = v unless v.is_a?(Exception) }
latest["failed"] = failed + manifest.fetch("errors", {}).map { |k, v| { "source" => k, "error" => v } }

FileUtils.mkdir_p(File.join(site, "v1"))
File.write(File.join(site, "v1", "latest.json"), JSON.generate(latest))
FileUtils.touch(File.join(site, ".nojekyll"))
File.write(File.join(site, "index.html"), <<~HTML)
  <!doctype html><meta charset="utf-8"><title>Aquatic Park API</title>
  <h1>Aquatic Park API</h1>
  <p><a href="v1/latest.json">v1/latest.json</a>: data fetched #{manifest["fetchedAt"]}#{failed.empty? ? "" : " (failed: #{failed.map { _1["feed"] }.join(", ")})"}.</p>
  <p>Raw history: the <code>data</code> branch of <a href="https://github.com/bensheldon/aquatic-park/tree/data">bensheldon/aquatic-park</a>.</p>
HTML
puts "built #{File.join(site, "v1", "latest.json")} from data fetched #{manifest["fetchedAt"]}"
exit(failed.size == sections.size ? 1 : 0)
