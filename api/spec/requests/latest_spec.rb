# frozen_string_literal: true

RSpec.describe "GET /v1/latest.json" do
  before do
    allow(DataStore).to receive(:latest).and_return([fixture_raw, fixture_manifest])
  end

  it "returns every section" do
    get "/v1/latest.json"
    expect(response).to have_http_status(:ok)
    json = response.parsed_body
    expect(json).to include("version" => 1, "fetchedAt" => fixture_manifest["fetchedAt"], "failed" => [])
    expect(json.keys).to include("current", "tide", "waterTemp", "quality", "weather", "webcam")
  end

  it "has a home page linking to it" do
    get "/"
    expect(response.body).to include("/v1/latest.json")
  end
end

RSpec.describe "GET /v1/bay.json" do
  it "returns the bay stations" do
    allow(DataStore).to receive(:latest).and_return([fixture_raw, fixture_manifest])
    get "/v1/bay.json"
    expect(response.parsed_body["stations"].map { _1["id"] }).to eq ["PCT0291"]
  end

  it "is empty, not missing, before the first bay fetch" do
    allow(DataStore).to receive(:latest).and_return([fixture_raw.except("noaa-bay-currents"), fixture_manifest])
    get "/v1/bay.json"
    expect(response.parsed_body["stations"]).to eq []
  end
end
