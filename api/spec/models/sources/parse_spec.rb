# frozen_string_literal: true

RSpec.describe Sources::Parse do
  let(:fetched_at) { Time.utc(2026, 12, 28, 7, 56) }

  def samples(source, body) = described_class.parse(source, JSON.generate(body), fetched_at)["samples"]

  describe "the city's samples" do
    def row(day, value, created, id = "A") = { "sample_date" => "#{day}T00:00:00.000", "data" => value, ":created_at" => created, "uniqueid" => id }

    it "asks DataSF for the time each row was added" do
      expect(Sources::Fetch.datasf_url(5)).to include("$select=:*,*", "$limit=5")
    end

    it "doesn't use a time that several days share, which is when the dataset was reloaded" do
      reload = "2025-12-04T00:19:41.024Z"
      points = samples("datasf-entero", [row("2025-12-08", "<10", "2025-12-10T07:03:50.769Z"), row("2025-12-01", "10", reload), row("2025-11-24", "20", reload)])
      expect(points.to_h { [_1["t"], _1["addedAt"]] }).to eq("2025-12-08" => "2025-12-10T07:03:50Z", "2025-12-01" => nil, "2025-11-24" => nil)
    end

    it "keeps the sample when the time is missing, unreadable or impossible" do
      points = samples("datasf-entero", [row("2026-12-21", "52", nil), row("2026-12-22", "10", "soon"), row("2026-12-23", "20", "2027-01-05T07:00:00Z"),
                                         row("2026-12-24", "30", "2026-12-20T07:00:00Z")])
      expect(points.map { _1["value"] }).to match_array %w[52 10 20 30]
      expect(points).to all(satisfy { !_1.key?("addedAt") })
    end

    it "uses the newest of a day's rows, reported when the first one was, in whatever order they come" do
      rows = [row("2026-12-21", "520", "2026-12-24T07:04:00Z", "B"), row("2026-12-21", "52", "2026-12-23T07:04:00Z", "A")]
      [rows, rows.reverse].each do |body|
        expect(samples("datasf-entero", body)).to match [include("value" => "520", "addedAt" => "2026-12-23T07:04:00Z")]
      end
    end
  end

  describe "Surfrider's sample" do
    def body(**site) = { "sites" => [{ "key" => Sources::Fetch::BEACH, "date" => "2026-07-09", "value" => 10.0, **site }] }

    it "stores the time sampled in UTC, from San Francisco time" do
      expect(samples("bwtf-surfrider", body("time" => "12:30")).first).to include("t" => "2026-07-09", "sampledAt" => "2026-07-09T19:30:00Z")
    end

    it "stores the sample without a time when the time is missing or unreadable" do
      [nil, "", "noon", "25:99"].each do |time|
        point = samples("bwtf-surfrider", body("time" => time)).first
        expect(point).to include("t" => "2026-07-09", "value" => 10.0)
        expect(point).not_to have_key("sampledAt")
      end
    end
  end
end
