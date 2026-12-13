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
