# frozen_string_literal: true

# docs/api/v1.openapi.yaml is the contract the iOS app depends on.
RSpec.describe "v1 API" do
  include Skooma::RSpec[Rails.root.join("docs/api/v1.openapi.yaml")]

  let(:fetched_at) { Time.zone.parse(fixture_manifest["fetchedAt"]) }

  # The stored data, as if every fixture had just been fetched.
  def store(raw, errors: {})
    series = Sources.from_raw(raw, fetched_at)
    allow(Sources).to receive(:summary).and_return({ "fetchedAt" => fixture_manifest["fetchedAt"], "errors" => errors })
    allow(Sources).to receive(:read_all).and_return(series)
    allow(Sources).to receive(:read) { |source, **| series[source] || {} }
  end

  before { store(fixture_raw) }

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

    it "lists every source with its fetched at, the last successful fetch" do
      allow(Sources).to receive(:status) { |name| { "source" => name, "lastSuccess" => (fixture_manifest["fetchedAt"] unless name == "nws-grid"),
                                                     "lastError" => { "at" => fixture_manifest["fetchedAt"], "message" => "503" } } }
      get "/v1/latest.json"
      expect(response).to conform_schema(200)
      sources = response.parsed_body["sources"].index_by { _1["name"] }
      expect(sources.keys).to match_array(Sources::Fetch.source_names + ["noaa-bay-currents"])
      expect(sources["noaa-current-curve"]).to include("displayName" => "NOAA current predictions", "provider" => "NOAA CO-OPS",
                                                       "usage" => "The current's speed through the day", "fetchedAt" => fixture_manifest["fetchedAt"])
      expect(sources["nws-grid"]["fetchedAt"]).to be_nil
    end

    it "conforms when sources fail" do
      store(fixture_raw.except("nws-grid"), errors: { "nws-grid" => "503" })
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
      store(fixture_raw.except("noaa-bay-currents"))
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
