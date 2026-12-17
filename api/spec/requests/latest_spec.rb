# frozen_string_literal: true

# docs/api/v1.openapi.yaml is the contract the iOS app depends on.
RSpec.describe "v1 API" do
  include Skooma::RSpec[Rails.root.join("docs/api/v1.openapi.yaml")]

  before do
    allow(DataStore).to receive(:latest).and_return([fixture_raw, fixture_manifest])
    series = Sources.from_raw(fixture_raw, Time.zone.parse(fixture_manifest["fetchedAt"]))
    allow(Sources).to receive(:read_all).and_return(series)
    allow(Sources).to receive(:read) { |source, **| series[source] }
  end

  it "is a valid OpenAPI document" do
    expect(skooma_openapi_schema).to be_valid_document
  end

  describe "GET /v1/latest.json" do
    it "returns every section, conforming to the schema" do
      get "/v1/latest.json"
      expect(response).to conform_schema(200)
      expect(response.parsed_body).to include("version" => 1, "fetchedAt" => fixture_manifest["fetchedAt"], "failed" => [])
      expect(response.parsed_body.keys).to include("current", "tide", "waterTemp", "quality", "weather", "webcam")
    end

    it "conforms when sources fail" do
      allow(DataStore).to receive(:latest).and_return([fixture_raw.except("nws-grid"), fixture_manifest.merge("errors" => { "nws-grid" => "503" })])
      get "/v1/latest.json"
      expect(response).to conform_schema(200)
      expect(response.parsed_body["failed"]).to include("source" => "nws-grid", "error" => "503")
    end
  end

  describe "GET /v1/bay.json" do
    it "returns the bay stations" do
      get "/v1/bay.json"
      expect(response).to conform_schema(200)
      expect(response.parsed_body["stations"].map { _1["id"] }).to eq ["PCT0291"]
    end

    it "is empty, not missing, before the first bay fetch" do
      allow(DataStore).to receive(:latest).and_return([fixture_raw.except("noaa-bay-currents"), fixture_manifest])
      get "/v1/bay.json"
      expect(response).to conform_schema(200)
      expect(response.parsed_body["stations"]).to eq []
    end
  end

  it "has a home page with the app's name, icon and GitHub link" do
    get "/"
    expect(response.body).to include("Aquatic Park", "icon.png", "https://github.com/bensheldon/aquatic-park")
  end
end
