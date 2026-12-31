# frozen_string_literal: true

RSpec.describe Sources::Spotter do
  let(:body) { FIXTURES.join("sofar-spotter.json").read }
  let(:csvs) { JSON.parse(body) }
  let(:now) { Time.utc(2026, 12, 22, 23, 40, 20) }
  let(:dir) { Pathname.new(Dir.mktmpdir) }

  before { allow(Sources).to receive(:path).and_return(dir) }
  after { FileUtils.rm_rf(dir) }

  def stub_sofar(csv_status: 200)
    stub_request(:get, "https://api.sofarocean.com/fetch/get-view-token?domain=spotters")
      .to_return(body: JSON.generate("status" => "success", "data" => { "viewToken" => "secret-token" }))
    { "embedded" => "download", "mooring" => "download-sensor-data" }.each do |name, path|
      stub_request(:get, %r{\Ahttps://api\.sofarocean\.com/fetch/#{path}\?}).to_return(status: csv_status, body: csvs[name].b) # raw bytes, as from Net::HTTP
    end
  end

  def run(at) = Sources.record("sofar-spotter", (described_class.fetch(at) rescue $!), at)

  describe "parsing" do
    it "reads the hdr and embedded readings, with nulls left out of storage" do
      series = described_class.parse(body)
      expect(series["waves"].find { _1["t"] == "2026-12-22T23:00:00Z" })
        .to include("heightM" => 0.23, "meanPeriodS" => 4.965, "meanDirectionDeg" => 323.101, "partition0HeightM" => 0.156, "kind" => "measured")
      expect(series["wavesEmbedded"].find { _1["t"] == "2026-12-22T23:10:00Z" }).to include("heightM" => 0.23, "peakPeriodS" => 7.32)
      expect(series["wavesEmbedded"].first).not_to have_key("partition0HeightM")
    end

    it "reads both water sensors and the current, with Sofar's values unchanged" do
      series = described_class.parse(body)
      expect(series["waterTemp"].find { _1["t"] == "2026-12-22T23:05:10Z" }).to include("sensor1C" => 14.36, "sensor2C" => 14.34)
      expect(series["current"].find { _1["t"] == "2026-12-22T23:05:10Z" }).to include("speedCmS" => 23.31, "directionRad" => 3.999)
    end

    it "accepts CSVs with no readings" do
      empty = JSON.generate(csvs.transform_values { _1.lines.first })
      expect(described_class.parse(empty)).to eq({})
    end

    it "takes an empty file as no new readings" do
      expect(described_class.parse(JSON.generate("embedded" => "", "mooring" => "\n"))).to eq({})
      expect(described_class.parse(JSON.generate(csvs.merge("embedded" => ""))).keys).to contain_exactly("waterTemp", "current")
    end

    it "rejects a format it doesn't know, rather than guessing" do
      renamed = csvs.merge("embedded" => csvs["embedded"].sub("Significant Wave Height (m)", "Wave Height (ft)"))
      garbled = csvs.merge("mooring" => csvs["mooring"].sub("14.36", "warm"))
      short = csvs.merge("embedded" => "#{csvs["embedded"].lines.first}4.04,0\n")
      html = csvs.merge("embedded" => "<!doctype html>")
      expect { described_class.parse(JSON.generate(renamed)) }.to raise_error(/no Significant Wave Height/)
      expect { described_class.parse(JSON.generate(garbled)) }.to raise_error(ArgumentError)
      expect { described_class.parse(JSON.generate(short)) }.to raise_error(/don't match the header/)
      expect { described_class.parse(JSON.generate(html)) }.to raise_error(/has changed/)
    end
  end

  describe "fetching" do
    it "asks for a token, uses it for that run, and never stores it" do
      stub_sofar
      run(now)
      expect(a_request(:get, /download/).with(headers: { "view_token" => "secret-token", "User-Agent" => Sources::Fetch::USER_AGENT })).to have_been_made.twice
      expect(Sources.status("sofar-spotter")).to include("lastSuccess" => "2026-12-22T23:40:20Z")
      stored = dir.glob("**/*").select(&:file?).map(&:read).join
      expect(stored).to include("sensor1C")
      expect(stored).not_to include("secret-token")
    end

    it "records a refusal without raising, and keeps what's stored" do
      stub_sofar
      run(now)
      stub_sofar(csv_status: 401)
      expect(run(now + 1.hour)).to be_a(RuntimeError)
      expect(Sources.status("sofar-spotter")).to include("lastSuccess" => "2026-12-22T23:40:20Z", "lastError" => include("message" => "401 from api.sofarocean.com"))
      expect(Sources.read("sofar-spotter", from: now)["waves"].last).to include("heightM" => 0.23)
    end

    it "asks for the time since the last reading, up to 48 hours, so readings sent late after a quiet spell aren't missed" do
      stub_sofar
      run(now)
      csvs.transform_values! { "" }
      stub_sofar
      newest = Sources.read("sofar-spotter", from: now).values.flatten.map { _1["t"] }.max
      { now + 1.hour => Time.zone.parse(newest) - 3.hours, now + 13.hours => Time.zone.parse(newest) - 3.hours, now + 60.hours => now + 12.hours }.each do |at, start|
        run(at)
        expect(Sources.status("sofar-spotter")["lastSuccess"]).to eq at.iso8601
        expect(a_request(:get, /download\?/).with(query: hash_including("startDate" => start.utc.iso8601(3), "endDate" => at.iso8601(3)))).to have_been_made.once
      end
    end

    it "doesn't fetch again within 30 minutes, even after a failure" do
      stub_sofar(csv_status: 500)
      run(now)
      expect(described_class.due?(now + 29.minutes)).to be false
      expect(described_class.due?(now + 30.minutes)).to be true
    end
  end

  it "is fetched with the other sources, unless it was tried in the last 30 minutes" do
    stub_request(:get, /./).to_return(status: 503)
    allow(Sources::Fetch).to receive(:fetch_sfbofs_water_temp).and_raise("503")
    expect(Sources::Fetch.fetch_raw(now)["sofar-spotter"]).to be_a(RuntimeError)
    Sources.record("sofar-spotter", RuntimeError.new("503"), now)
    expect(Sources::Fetch.fetch_raw(now + 10.minutes)).not_to have_key("sofar-spotter")
  end

  describe "keeping it apart from the other sources" do
    it "never reaches latest.json's data, errors or the stale check" do
      Sources.record("sofar-spotter", RuntimeError.new("503"), now)
      expect(Sources.summary).to eq("fetchedAt" => nil, "errors" => {})
      Sources.record("sofar-spotter", body, now)
      expect(Sources.summary["fetchedAt"]).to be_nil
      expect(Sources.read_all(from: now)).to eq({})
      expect(Sources.catalog.map { _1["name"] }).not_to include("sofar-spotter")
      expect(Sources.stale(now)).not_to have_key("sofar-spotter")
    end
  end
end
