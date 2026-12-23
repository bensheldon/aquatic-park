# frozen_string_literal: true

RSpec.describe SpotterPayload do
  let(:series) { Sources::Spotter.parse(FIXTURES.join("sofar-spotter.json").read) }
  let(:now) { Time.utc(2026, 12, 22, 23, 40, 20) }
  let(:status) { { "lastSuccess" => "2026-12-22T23:40:20Z" } }

  def build(series: self.series, status: self.status, now: self.now) = described_class.build(series: series, status: status, now: now)

  it "has the latest readings, their age and the buoy's details" do
    payload = build
    expect(payload).to include("latestAt" => "2026-12-22T23:05:10Z", "ageMinutes" => 35, "stale" => false, "error" => nil)
    expect(payload["position"]).to include("lat" => 37.81087, "lon" => -122.42418)
    expect(payload["source"]).to include("id" => "SPOT-33648C", "url" => "https://spotter.sofarocean.com/public/SPOT-33648C")
    expect(payload["latest"]["waves"]).to include("t" => "2026-12-22T23:00:00Z", "heightM" => 0.23, "processing" => "hdr")
  end

  it "uses the buoy's own readings only where the dashboard has none within 30 minutes" do
    expect(build["history"]["waves"].map { _1["processing"] }.uniq).to eq ["hdr"]
    own = build(series: series.merge("waves" => series["waves"].select { _1["t"] < "2026-12-22T22:30" }))
    expect(own["latest"]["waves"]).to include("t" => "2026-12-22T23:10:00Z", "processing" => "embedded", "swellHeightM" => nil)
  end

  it "keeps a missing value as null" do
    points = series["waterTemp"].map { _1.except("sensor2C") }
    expect(build(series: series.merge("waterTemp" => points))["latest"]["waterTemp"]).to include("sensor1C" => 14.36, "sensor2C" => nil)
  end

  it "says when the readings are stale, and keeps the last ones" do
    payload = build(now: now + 3.days)
    expect(payload).to include("stale" => true, "ageMinutes" => 35 + (3 * 24 * 60))
    expect(payload["latest"]["waves"]["heightM"]).to eq 0.23
    expect(payload["history"]["waves"]).to eq []
  end

  it "is empty, not failed, without data or with broken data" do
    expect(build(series: {}, status: {})).to include("latestAt" => nil, "ageMinutes" => nil, "stale" => true, "position" => nil)
    expect(build(series: { "waves" => [{ "t" => "nonsense" }] })["error"]["message"]).to match(/can't be read/)
  end
end
