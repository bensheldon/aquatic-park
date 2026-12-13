# frozen_string_literal: true

# The v1 contract the iOS app depends on (ios/AquaticPark/Sources/Parsers.swift, ParsedFeeds(api:)).
# Within v1, fields may be added but not renamed, removed or retyped; a breaking change needs v2.
RSpec.describe "v1/latest.json contract" do
  subject(:json) { JSON.parse(LatestPayload.build(raw: fixture_raw, manifest: fixture_manifest).to_json) }

  def point?(p) = p.is_a?(Hash) && p["t"].is_a?(String) && p["v"].is_a?(Numeric)
  def event?(e) = point?(e) && e["type"].is_a?(String)

  it "has the top-level fields" do
    expect(json).to include("version" => 1, "fetchedAt" => a_kind_of(String), "failed" => a_kind_of(Array))
  end

  it "has the sections and fields the app reads, with the right types" do
    expect(json["tide"]["hilo"]).to all(satisfy { event?(_1) })
    expect(json["current"]["curve"]).to all(satisfy { point?(_1) })
    expect(json["current"]["events"]).to all(satisfy { event?(_1) })
    expect(json["weather"]["hourly"]).to all(include("t" => a_kind_of(String), "temp" => a_kind_of(Numeric), "windDir" => a_kind_of(String),
                                                     "windMph" => a_kind_of(Numeric), "sky" => a_kind_of(String)))
    %w[temperatureF observedF rainChance windMph skyCover].each { |k| expect(json["weather"][k]).to all(satisfy { point?(_1) }), k }
    expect(json["quality"]["cityStatus"]).to include("status" => a_kind_of(String))
    expect(json["quality"]["citySample"]).to include("value" => a_kind_of(String), "date" => a_kind_of(String), "over" => be_in([true, false]))
    expect(json["quality"]["surfrider"]).to include("over" => be_in([true, false]), "caution" => be_in([true, false]), "stale" => be_in([true, false]))
    expect(json["waterTemp"]).to include("name" => a_kind_of(String), "latest" => satisfy { point?(_1) })
    expect(json["waterTemp"]["history"]).to all(satisfy { point?(_1) })
    expect(json["webcam"]).to include("youtubeId" => a_kind_of(String))
  end
end

RSpec.describe "DataStore source health" do
  let(:dir) { Pathname.new(Dir.mktmpdir) }

  before { allow(DataStore).to receive(:path).and_return(dir) }
  after { FileUtils.rm_rf(dir) }

  it "flags sources that haven't succeeded within their window" do
    now = Time.current
    DataStore.write(Feeds.fetch_raw_names.to_h { [_1, "{}"] }.merge("noaa-bay-currents" => "{}"), now - 4.hours)
    DataStore.write(Feeds.fetch_raw_names.to_h { [_1, "{}"] }.merge("nws-grid" => RuntimeError.new("503")), now)
    expect(DataStore.stale_sources(now).keys).to eq ["nws-grid"]
  end
end
