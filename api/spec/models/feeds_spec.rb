# frozen_string_literal: true

RSpec.describe Feeds do
  let(:fetched_at) { Time.zone.parse(fixture_manifest["fetchedAt"]) }

  describe "helpers" do
    it "parses ISO-8601 durations into whole hours" do
      expect(described_class.duration_hours("PT3H")).to eq 3
      expect(described_class.duration_hours("P1DT6H")).to eq 30
      expect(described_class.duration_hours("PT0H")).to eq 1
    end

    it "expands gridpoint series hourly and converts units" do
      values = [{ "validTime" => "2026-12-13T08:00:00+00:00/PT2H", "value" => 10 }, { "validTime" => "2026-12-13T10:00:00+00:00/PT1H", "value" => nil }]
      expect(described_class.series(values) { |c| c * 9.0 / 5 + 32 })
        .to eq [{ "t" => "2026-12-13T08:00:00Z", "v" => 50.0 }, { "t" => "2026-12-13T09:00:00Z", "v" => 50.0 }]
    end

    it "reads NOAA GMT times as UTC" do
      expect(described_class.noaa_time("2026-12-13 15:31")).to eq "2026-12-13T15:31:00Z"
    end

    it "formats NOAA begin dates" do
      expect(described_class.begin_date(Time.utc(2026, 12, 13, 14, 20), 12)).to eq "20261213%2002:00"
    end

    it "trims the NWS grid to the fields the app uses" do
      grid = JSON.generate({ "properties" => { "temperature" => { "values" => [] }, "dewpoint" => {}, "updateTime" => "x" } })
      expect(JSON.parse(described_class.trim_grid(grid))["properties"].keys).to contain_exactly("temperature", "updateTime")
    end
  end

  describe ".normalize (captured responses in spec/fixtures)" do
    subject(:sections) { described_class.normalize(fixture_raw, fetched_at) }

    it "builds every section" do
      expect(sections.keys).to contain_exactly("current", "quality", "tide", "waterTemp", "waterTempModel", "weather", "webcam")
      sections.each { |k, v| expect(v).not_to be_a(Exception), "#{k}: #{v.inspect}" }
    end

    it "has the shapes the app reads" do
      expect(sections["current"]["curve"].size).to be > 100
      expect(sections["current"]["events"].map { _1["type"] }.uniq).to all(be_in(%w[flood ebb slack]))
      expect(sections["tide"]["hilo"].map { _1["type"] }.uniq).to all(be_in(%w[H L]))
      expect(sections["tide"]["hilo"].first["t"]).to match(/\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ\z/)
      expect(sections["weather"]["hourly"].size).to eq 72
      expect(sections["weather"]["hourly"].first["windMph"]).to be_an(Integer)
      expect(sections["webcam"]["youtubeId"]).to match(/\A[A-Za-z0-9_-]{11}\z/)
    end

    it "uses the first water temperature station with a recent reading" do
      expect(sections["waterTemp"]["name"]).to eq "Alameda" # Golden Gate's sensor is offline in the fixture
      expect(described_class.normalize(fixture_raw, fetched_at + 4.hours)["waterTemp"]).to be_a(RuntimeError)
    end

    it "fails only the section whose source is missing" do
      s = described_class.normalize(fixture_raw.except("nws-grid"), fetched_at)
      expect(s["weather"]).to be_a(KeyError)
      expect(s["current"]).not_to be_a(Exception)
    end

    it "marks city samples over the enterococcus limit" do
      raw = fixture_raw.merge("datasf-entero" => JSON.generate([{ "sample_date" => "2026-12-07T00:00:00.000", "data" => "130" },
                                                                { "sample_date" => "2026-11-30T00:00:00.000", "data" => "<10" }]))
      q = described_class.normalize(raw, fetched_at)["quality"]
      expect(q["citySample"]).to eq("date" => "2026-12-07", "value" => "130", "over" => true)
      expect(q["citySamples"].last["over"]).to be false
    end
  end
end

RSpec.describe "Feeds.bay" do
  it "turns the stored bay responses into stations with events, skipping stations without data" do
    out = Feeds.bay(FIXTURES.join("noaa-bay-currents.json").read)
    expect(out["stations"].size).to eq 1
    s = out["stations"].first
    expect(s).to include("id" => "PCT0291", "lat" => 37.82783, "lon" => -122.43033, "floodDir" => 70, "ebbDir" => 266)
    expect(s["events"].first).to eq("t" => "2026-12-13T05:49:00Z", "type" => "slack", "v" => 0.0)
  end

  describe "SFBOFS model water temperature" do
    it "reads OPeNDAP text responses" do
      names = <<~TXT
        Dataset {
            String name_station[station = 3];
        } NOAA/SFBOFS/x.nc;
        ---------------------------------------------
        name_station[3]
        "x941-4290           ", "x941-4305           ", "Alcatraz            "
      TXT
      expect(Feeds.parse_opendap_strings(names)).to eq ["x941-4290", "x941-4305", "Alcatraz"]

      values = <<~TXT
        ---------------------------------------------
        time[2]
        4.404348E8, 4.404384E8

        temp[2][1][1]
        [0][0], 15.197165
        [1][0], 15.208086
      TXT
      expect(Feeds.parse_opendap_numbers(values, "time")).to eq [440_434_800.0, 440_438_400.0]
      expect(Feeds.parse_opendap_numbers(values, "temp")).to eq [15.197165, 15.208086]
    end

    it "tries the newest model runs that should be published, newest first" do
      runs = Feeds.sfbofs_runs(Time.utc(2026, 12, 16, 16, 0))
      expect(runs.first(3)).to eq [Time.utc(2026, 12, 16, 9), Time.utc(2026, 12, 16, 3), Time.utc(2026, 12, 15, 21)]
      expect(Feeds.sfbofs_runs(Time.utc(2026, 12, 16, 16, 31)).first).to eq Time.utc(2026, 12, 16, 15)
    end

    it "converts the forecast to °F" do
      d = JSON.parse(fixture_raw.fetch("sfbofs-water-temp"))
      model = Feeds.water_temp_model(d)
      expect(model).to include("name" => "North Point, Pier 41", "run" => d["run"])
      expect(model["points"].first).to eq("t" => d["times"].first, "v" => (d["celsius"].first * 9 / 5.0 + 32).round(1))
    end
  end
end
