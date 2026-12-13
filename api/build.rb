#!/usr/bin/env ruby
# frozen_string_literal: true

# Builds the static Aquatic Park API into a site directory (the gh-pages checkout):
#
#   v1/latest.json                 everything the app needs, one request
#   v1/history/YYYY/MM/DD.json     one file per SF-local day, merged across hourly runs
#   v1/history/index.json          list of days with history
#
# A feed that fails keeps its previous value in latest.json and is listed in "failed".
#
# Usage: ruby api/build.rb SITE_DIR

require "fileutils"
require_relative "lib/feeds"

SF_OFFSET_ZONE = "America/Los_Angeles"

site = ARGV.fetch(0) { abort "usage: build.rb SITE_DIR" }
v1 = File.join(site, "v1")
FileUtils.mkdir_p(File.join(v1, "history"))
now = Time.now.utc

latest_path = File.join(v1, "latest.json")
previous = File.exist?(latest_path) ? JSON.parse(File.read(latest_path)) : {}

sections = {
  "current" => -> { Feeds.current(now) },
  "tide" => -> { Feeds.tide(now) },
  "waterTemp" => -> { Feeds.water_temp(now) },
  "quality" => -> { Feeds.quality },
  "weather" => -> { Feeds.weather },
  "webcam" => -> { Feeds.webcam }
}

latest = { "version" => 1, "generatedAt" => Feeds.iso(now), "location" => {
  "name" => "Aquatic Park, San Francisco", "lat" => 37.8065, "lon" => -122.4233, "timeZone" => SF_OFFSET_ZONE
} }
failed = []
# Fetch the feeds in parallel; each is independent.
results = sections.to_h { |key, fetch| [key, Thread.new { fetch.call rescue $! }] }.transform_values(&:value)
results.each do |key, value|
  if value.is_a?(Exception)
    warn "#{key}: #{value.message}"
    failed << { "feed" => key, "error" => value.message }
    latest[key] = previous[key] if previous[key]
  else
    latest[key] = value
  end
end
latest["failed"] = failed
File.write(latest_path, JSON.generate(latest)) # compact: the app downloads this hourly

# --- History: one file per SF-local day ---

def sf_day(iso)
  ENV["TZ"] = SF_OFFSET_ZONE
  Time.parse(iso).localtime.strftime("%Y-%m-%d")
ensure
  ENV.delete("TZ")
end

def merge_points(old, new)
  (Array(old) + Array(new)).uniq { |p| p["t"] }.sort_by { |p| p["t"] }
end

days = Hash.new { |h, k| h[k] = {} }
add = ->(key, points) { Array(points).group_by { |p| sf_day(p["t"]) }.each { |d, ps| (days[d][key] ||= []).concat(ps) } }

# Observations accumulate; predictions for a day are replaced by the newest run.
add.call("waterTempF", latest.dig("waterTemp", "history")) if results["waterTemp"].is_a?(Hash)
add.call("airTempObservedF", latest.dig("weather", "observedF")) if results["weather"].is_a?(Hash)
add.call("currentPrediction", latest.dig("current", "curve")) if results["current"].is_a?(Hash)
add.call("currentEvents", latest.dig("current", "events")) if results["current"].is_a?(Hash)
add.call("tideHiLo", latest.dig("tide", "hilo")) if results["tide"].is_a?(Hash)
today = sf_day(Feeds.iso(now))
if results["quality"].is_a?(Hash)
  q = latest["quality"]
  days[today]["quality"] = [{ "t" => Feeds.iso(now), "cityStatus" => q["cityStatus"], "citySample" => q["citySample"],
                              "surfrider" => q["surfrider"] }]
end
days[today]["webcam"] = [{ "t" => Feeds.iso(now), "youtubeId" => latest.dig("webcam", "youtubeId") }] if latest["webcam"]

days.each do |day, data|
  y, m, d = day.split("-")
  path = File.join(v1, "history", y, m, "#{d}.json")
  FileUtils.mkdir_p(File.dirname(path))
  old = File.exist?(path) ? JSON.parse(File.read(path)) : { "date" => day }
  data.each do |key, points|
    old[key] = if %w[currentPrediction currentEvents tideHiLo].include?(key)
                 merge_points([], points) # newest prediction wins
               elsif %w[quality webcam].include?(key)
                 # keep one entry per distinct value, so the day shows when things changed
                 (Array(old[key]) + points).uniq { |e| e.except("t") }
               else
                 merge_points(old[key], points)
               end
  end
  File.write(path, JSON.pretty_generate(old))
end

index = Dir.glob(File.join(v1, "history", "*", "*", "*.json")).map { |p| p.split("/").last(3).join("-").delete_suffix(".json") }.sort
File.write(File.join(v1, "history", "index.json"), JSON.pretty_generate({ "days" => index }))

FileUtils.touch(File.join(site, ".nojekyll"))
File.write(File.join(site, "index.html"), <<~HTML)
  <!doctype html><meta charset="utf-8"><title>Aquatic Park API</title>
  <h1>Aquatic Park API</h1>
  <p>Updated hourly. <a href="v1/latest.json">v1/latest.json</a> · <a href="v1/history/index.json">history</a></p>
  <p>Last build: #{Feeds.iso(now)}#{failed.empty? ? "" : " (failed: #{failed.map { _1["feed"] }.join(", ")})"}</p>
HTML

puts "built #{latest_path} (#{failed.empty? ? "all feeds ok" : "failed: #{failed.map { _1["feed"] }.join(", ")}"}); #{days.size} history day(s) updated"
exit(failed.size == sections.size ? 1 : 0)
