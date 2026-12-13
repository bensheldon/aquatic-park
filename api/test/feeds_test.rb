# frozen_string_literal: true

require "minitest/autorun"
require_relative "../lib/feeds"

class FeedsTest < Minitest::Test
  def test_duration_hours
    assert_equal 3, Feeds.duration_hours("PT3H")
    assert_equal 30, Feeds.duration_hours("P1DT6H")
    assert_equal 1, Feeds.duration_hours("PT0H")
  end

  def test_series_expands_and_converts
    values = [{ "validTime" => "2026-12-13T08:00:00+00:00/PT2H", "value" => 10 }, { "validTime" => "2026-12-13T10:00:00+00:00/PT1H", "value" => nil }]
    s = Feeds.series(values) { |c| c * 9.0 / 5 + 32 }
    assert_equal [{ "t" => "2026-12-13T08:00:00Z", "v" => 50.0 }, { "t" => "2026-12-13T09:00:00Z", "v" => 50.0 }], s
  end

  def test_noaa_time_is_utc
    assert_equal "2026-12-13T15:31:00Z", Feeds.noaa_time("2026-12-13 15:31")
  end

  def test_begin_date
    assert_equal "20261213%2002:00", Feeds.begin_date(Time.utc(2026, 12, 13, 14, 20), 12)
  end
end
