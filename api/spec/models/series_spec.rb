# frozen_string_literal: true

RSpec.describe Series do
  def pt(t, v, kind, issued = nil) = { "t" => t, "v" => v, "kind" => kind, "issued" => issued }.compact

  it "replaces stored forecasts over the span a newer forecast covers" do
    stored = [pt("01", 1, "forecast", "a"), pt("02", 2, "forecast", "a"), pt("03", 3, "forecast", "a"), pt("05", 5, "forecast", "a")]
    fresh = [pt("02", 20, "forecast", "b"), pt("04", 40, "forecast", "b")]
    expect(described_class.merge(stored, fresh)).to eq [pt("01", 1, "forecast", "a"), pt("02", 20, "forecast", "b"),
                                                         pt("04", 40, "forecast", "b"), pt("05", 5, "forecast", "a")]
  end

  it "never replaces a measurement with a forecast, but a newer measurement wins" do
    stored = [pt("01", 1, "measured"), pt("02", 2, "measured")]
    fresh = [pt("01", 10, "forecast", "b"), pt("02", 20, "measured")]
    expect(described_class.merge(stored, fresh)).to eq [pt("01", 1, "measured"), pt("02", 20, "measured")]
  end

  it "keeps everything stored" do
    stored = [pt("2020-01-01", 1, "measured")]
    expect(described_class.merge(stored, [pt("2026-12-01", 2, "measured")]).size).to eq 2
  end

  it "stores one file per source and merges each fetch into it" do
    dir = Pathname.new(Dir.mktmpdir)
    allow(DataStore).to receive(:path).and_return(dir)
    entero = ->(date, value) { JSON.generate([{ "sample_date" => "#{date}T00:00:00.000", "data" => value }]) }
    described_class.update("datasf-entero", entero.("2026-12-01", "<10"), Time.utc(2026, 12, 2))
    described_class.update("datasf-entero", entero.("2026-12-08", "130"), Time.utc(2026, 12, 9))
    samples = described_class.read("datasf-entero")["samples"]
    expect(samples.map { _1["t"] }).to eq %w[2026-12-01 2026-12-08]
    expect(samples.last).to include("value" => "130", "over" => true, "kind" => "measured")
    expect(dir.join("sources/datasf-entero.json")).to exist
  ensure
    FileUtils.rm_rf(dir)
  end
end

RSpec.describe LatestPayload do
  subject(:payload) { described_class.build(series: Series.from_raw(fixture_raw, fetched_at), raw: fixture_raw, manifest: fixture_manifest) }

  let(:fetched_at) { Time.zone.parse(fixture_manifest["fetchedAt"]) }

  it "builds every section from the stored series" do
    expect(payload["failed"]).to eq []
    expect(payload.keys).to include("current", "quality", "tide", "waterTemp", "weather", "webcam")
    expect(payload["current"]["events"].map { _1["type"] }.uniq).to all(be_in(%w[flood ebb slack]))
    expect(payload["tide"]["hilo"].first.keys).to eq %w[t type v]
    expect(payload["weather"]["hourly"].first["windMph"]).to be_an(Integer)
    expect(payload["waterTemp"]).to include("name" => "Pier 41 model")
  end

  it "shows 48 hours of the past, however much is stored" do
    old = { "t" => (fetched_at - 3.days).utc.iso8601, "v" => 1.0, "kind" => "prediction" }
    series = Series.from_raw(fixture_raw, fetched_at)
    series["noaa-current-curve"]["curve"].unshift(old)
    p = described_class.build(series: series, raw: fixture_raw, manifest: fixture_manifest)
    expect(p["current"]["curve"].first["t"]).to be >= (fetched_at - 48.hours).utc.iso8601
  end

  it "fails only the section whose source is missing" do
    p = described_class.build(series: Series.from_raw(fixture_raw.except("nws-grid"), fetched_at), raw: fixture_raw, manifest: fixture_manifest)
    expect(p["failed"].map { _1["feed"] }).to eq ["weather"]
    expect(p).to include("current")
  end
end
