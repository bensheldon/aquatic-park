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

    it "tells no marine alerts from a failed fetch" do
      get "/v1/latest.json"
      expect(response.parsed_body["marineAlerts"]).to eq("zone" => "PZZ530", "checkedAt" => fixture_manifest["fetchedAt"], "alerts" => [])

      store(fixture_raw.except("nws-marine-alerts"), errors: { "nws-marine-alerts" => "503" })
      get "/v1/latest.json"
      expect(response).to conform_schema(200)
      expect(response.parsed_body).not_to have_key("marineAlerts")
      expect(response.parsed_body).to include("weather", "current")
      expect(response.parsed_body["failed"]).to include(include("feed" => "marineAlerts"), include("source" => "nws-marine-alerts"))
    end

    it "lists every source with its fetched at, the last successful fetch" do
      allow(Sources).to receive(:status) { |name| { "source" => name, "lastSuccess" => (fixture_manifest["fetchedAt"] unless name == "nws-grid"),
                                                     "lastError" => { "at" => fixture_manifest["fetchedAt"], "message" => "503" } } }
      get "/v1/latest.json"
      expect(response).to conform_schema(200)
      sources = response.parsed_body["sources"].index_by { _1["name"] }
      expect(sources.keys).to match_array(Sources::Fetch.source_names - [Sources::MarineAlerts::NAME] + ["noaa-bay-currents"])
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

  describe "GET /v1/latest.json with a beach warning" do
    %w[posted discharge closed something-new].each do |status|
      it "publishes #{status} without any sample, conforming to the schema" do
        day = fetched_at.in_time_zone(DayPayload::ZONE).to_date.iso8601
        replay = JSON.generate("stations" => { Sources::Fetch::BEACH => { day => status } })
        store(fixture_raw.except("datasf-entero", "bwtf-surfrider").merge("bwtf-replay" => replay))
        get "/v1/latest.json"
        expect(response).to conform_schema(200)
        expect(response.parsed_body["quality"]).to include("cityStatus" => { "date" => day, "status" => status },
                                                           "citySample" => nil, "citySamples" => [], "surfrider" => nil)
      end
    end

    it "conforms without a status" do
      store(fixture_raw.except("bwtf-replay"))
      get "/v1/latest.json"
      expect(response).to conform_schema(200)
      expect(response.parsed_body["quality"]).to include("cityStatus" => nil, "citySample" => include("value"))
    end

    it "says in the source list that National Park Service closures may not appear" do
      get "/v1/latest.json"
      usage = response.parsed_body["sources"].find { _1["name"] == "bwtf-replay" }["usage"]
      expect(usage).to include("National Park Service closures may not appear")
    end
  end

  describe "GET /v1/days/:date.json" do
    let(:date) { fetched_at.in_time_zone(DayPayload::ZONE).to_date }

    it "returns one day's forecasts, conforming to the schema" do
      get "/v1/days/#{date.iso8601}.json"
      expect(response).to conform_schema(200)
      body = response.parsed_body
      expect(body).to include("version" => 1, "date" => date.iso8601, "timeZone" => "America/Los_Angeles")
      day = Time.find_zone!(DayPayload::ZONE).local(date.year, date.month, date.day)
      times = body.dig("current", "curve").map { Time.zone.parse(_1["t"]) }
      expect(times).not_to be_empty
      expect(times).to all(be >= day - 12.hours).and(all(be < day + 36.hours))
    end

    it "has empty lists, not missing ones, for a day past the data" do
      get "/v1/days/#{(date + 30).iso8601}.json"
      expect(response).to conform_schema(200)
      expect(response.parsed_body.dig("current", "curve")).to eq []
    end

    it "publishes today in San Francisco and the next 89 days" do
      dates = DayPayload.dates(Time.zone.parse("2026-12-22T07:30:00Z"))
      expect(dates.first).to eq Date.new(2026, 12, 21)
      expect(dates.size).to eq 90
    end

    it "draws the current's curve from its events past NOAA's curve" do
      events = [{ "t" => "2027-02-01T00:00:00Z", "type" => "slack", "v" => 0 },
                { "t" => "2027-02-01T03:00:00Z", "type" => "flood", "v" => 2.0 },
                { "t" => "2027-02-01T06:00:00Z", "type" => "slack", "v" => 0 }]
      curve = DayPayload.curve_from_events(events)
      expect(curve.size).to eq 12
      expect(curve.first).to eq("t" => "2027-02-01T00:00:00Z", "v" => 0.0)
      expect(curve.find { _1["t"] == "2027-02-01T03:00:00Z" }["v"]).to eq 2.0
      expect(curve.find { _1["t"] == "2027-02-01T01:30:00Z" }["v"]).to eq 1.0
    end
  end

  describe "GET /v1/latest.json keeps the current and tide to 3 days" do
    it "leaves out what's further ahead" do
      get "/v1/latest.json"
      last = response.parsed_body.dig("current", "curve").map { Time.zone.parse(_1["t"]) }.max
      expect(last).to be <= fetched_at + 3.days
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
