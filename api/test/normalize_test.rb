# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require "fileutils"
require_relative "../lib/feeds"

# Raw responses captured from a real fetch (api/test/fixtures/latest), run through normalize.
class NormalizeTest < Minitest::Test
  FIXTURES = File.expand_path("fixtures/latest", __dir__)

  def raw
    Dir.glob(File.join(FIXTURES, "*.{json,html}")).reject { |p| p.end_with?("manifest.json") }
       .to_h { |p| [File.basename(p).sub(/\.(json|html)\z/, ""), File.read(p)] }
  end

  def fetched_at = Time.parse(JSON.parse(File.read(File.join(FIXTURES, "manifest.json")))["fetchedAt"])

  def test_every_section_builds
    sections = Feeds.normalize(raw, fetched_at)
    sections.each { |k, v| refute_kind_of Exception, v, "#{k}: #{v.inspect}" }
    assert_equal %w[current quality tide waterTemp weather webcam], sections.keys.sort
  end

  def test_shapes
    s = Feeds.normalize(raw, fetched_at)
    assert s["current"]["curve"].size > 100
    assert(s["current"]["events"].all? { |e| %w[flood ebb slack].include?(e["type"]) })
    assert(s["tide"]["hilo"].all? { |e| %w[H L].include?(e["type"]) })
    assert_match(/\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ\z/, s["tide"]["hilo"].first["t"])
    assert_equal 72, s["weather"]["hourly"].size
    assert_kind_of Integer, s["weather"]["hourly"].first["windMph"]
    assert_match(/\A[A-Za-z0-9_-]{11}\z/, s["webcam"]["youtubeId"])
  end

  def test_water_temp_skips_stale_or_empty_stations
    s = Feeds.normalize(raw, fetched_at)["waterTemp"]
    assert_equal "Alameda", s["name"] # Golden Gate's sensor is offline in the fixture
    stale = Feeds.normalize(raw, fetched_at + 4 * 3600)["waterTemp"]
    assert_kind_of RuntimeError, stale # nothing within 3 h of "now"
  end

  def test_a_missing_source_only_fails_its_section
    r = raw.tap { |h| h.delete("nws-grid") }
    s = Feeds.normalize(r, fetched_at)
    assert_kind_of KeyError, s["weather"]
    refute_kind_of Exception, s["current"]
  end

  def test_city_sample_over_limit
    r = raw.merge("datasf-entero" => JSON.generate([{ "sample_date" => "2026-12-07T00:00:00.000", "data" => "130" },
                                                     { "sample_date" => "2026-11-30T00:00:00.000", "data" => "<10" }]))
    q = Feeds.normalize(r, fetched_at)["quality"]
    assert_equal({ "date" => "2026-12-07", "value" => "130", "over" => true }, q["citySample"])
    refute q["citySamples"].last["over"]
  end

  def test_trims_keep_only_used_fields
    grid = JSON.generate({ "properties" => { "temperature" => { "values" => [] }, "dewpoint" => {}, "updateTime" => "x" } })
    assert_equal %w[temperature updateTime], JSON.parse(Feeds.trim_grid(grid))["properties"].keys.sort
  end
end

# build.rb end to end, offline: fixture data dir in, site out.
class BuildTest < Minitest::Test
  def test_builds_the_site
    Dir.mktmpdir do |tmp|
      data = File.join(tmp, "data")
      FileUtils.mkdir_p(data)
      FileUtils.cp_r(NormalizeTest::FIXTURES, File.join(data, "latest"))
      site = File.join(tmp, "site")
      out = `ruby #{File.expand_path("../build.rb", __dir__)} #{data} #{site} 2>&1`
      assert $?.success?, out
      j = JSON.parse(File.read(File.join(site, "v1", "latest.json")))
      assert_equal 1, j["version"]
      assert_equal [], j["failed"]
      assert File.exist?(File.join(site, "index.html"))
      assert File.exist?(File.join(site, ".nojekyll"))
    end
  end
end
