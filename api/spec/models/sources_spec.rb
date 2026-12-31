# frozen_string_literal: true

require "rake"

RSpec.describe Sources do
  def pt(t, v, kind, issued = nil) = { "t" => t, "v" => v, "kind" => kind, "issued" => issued }.compact

  it "replaces stored forecasts over the span a newer forecast covers" do
    stored = [pt("01", 1, "forecast", "a"), pt("02", 2, "forecast", "a"), pt("03", 3, "forecast", "a"), pt("05", 5, "forecast", "a")]
    fresh = [pt("02", 20, "forecast", "b"), pt("04", 40, "forecast", "b")]
    expect(described_class.merge(stored, fresh)).to eq [pt("01", 1, "forecast", "a"), pt("02", 20, "forecast", "b"),
                                                         pt("04", 40, "forecast", "b"), pt("05", 5, "forecast", "a")]
  end

  it "never replaces a measurement with a forecast, but a newer measurement wins" do
    stored = [pt("01", 1, "measured"), pt("02", 2, "measured")]
    fresh = [pt("01", 10, "forecast", "b"), pt("02", 20, "measured")]
    expect(described_class.merge(stored, fresh)).to eq [pt("01", 1, "measured"), pt("02", 20, "measured")]
  end

  it "keeps everything stored" do
    stored = [pt("2020-01-01", 1, "measured")]
    expect(described_class.merge(stored, [pt("2026-12-01", 2, "measured")]).size).to eq 2
  end

  describe "storage" do
    let(:dir) { Pathname.new(Dir.mktmpdir) }

    before { allow(Sources).to receive(:path).and_return(dir) }
    after { FileUtils.rm_rf(dir) }

    def entero(date, value) = JSON.generate([{ "sample_date" => "#{date}T00:00:00.000", "data" => value }])

    it "keeps a folder per source with a file per month, and reads from a given month on" do
      described_class.record("datasf-entero", entero("2026-11-24", "<10"), Time.utc(2026, 11, 25))
      described_class.record("datasf-entero", entero("2026-12-08", "130"), Time.utc(2026, 12, 9))
      expect(dir.join("sources/datasf-entero").children.map { _1.basename.to_s }.sort).to eq %w[2026-11.jsonl 2026-12.jsonl status.json]
      expect(described_class.read("datasf-entero", from: Time.utc(2026, 11, 1))["samples"].map { _1["t"] }).to eq %w[2026-11-24 2026-12-08]
      expect(described_class.read("datasf-entero", from: Time.utc(2026, 12, 1))["samples"].last).to include("value" => "130", "over" => true, "kind" => "measured")
    end

    it "records each source's last success and last error in its own status file" do
      described_class.record("datasf-entero", entero("2026-12-08", "130"), Time.utc(2026, 12, 9))
      described_class.record("datasf-entero", RuntimeError.new("503"), Time.utc(2026, 12, 9, 1))
      expect(described_class.status("datasf-entero")).to include("lastSuccess" => "2026-12-09T00:00:00Z",
                                                                  "lastError" => { "at" => "2026-12-09T01:00:00Z", "message" => "503" })
    end

    it "counts a response that doesn't parse as a failure" do
      result = described_class.record("noaa-tide-hilo", '{"error":{"message":"No data was found"}}', Time.utc(2026, 12, 9))
      expect(result).to be_a(KeyError)
      expect(described_class.status("noaa-tide-hilo")).to include("lastError" => include("message" => /predictions/))
      expect(described_class.status("noaa-tide-hilo")).not_to have_key("lastSuccess")
    end

    it "summarizes the last fetch from the status files" do
      described_class.record("datasf-entero", entero("2026-12-08", "130"), Time.utc(2026, 12, 9))
      described_class.record("nws-grid", RuntimeError.new("503"), Time.utc(2026, 12, 9))
      expect(described_class.summary).to eq("fetchedAt" => "2026-12-09T00:00:00Z", "errors" => { "nws-grid" => "503" })
    end

    describe "when a water test was taken and reported" do
      let(:seen) { Time.utc(2026, 12, 23, 7, 56) }

      def city(date, value, created = nil) = JSON.generate([{ "sample_date" => "#{date}T00:00:00.000", "data" => value, ":created_at" => created }.compact])

      def surfrider(date, value, time: "12:30")
        site = { "key" => Sources::Fetch::BEACH, "date" => date, "time" => time, "value" => value, "over" => false, "caution" => false, "stale" => false }
        JSON.generate("limit" => 104, "caution" => 36, "sites" => [site.compact])
      end

      def stored(source) = described_class.read(source, from: Time.utc(2026, 1, 1))["samples"].index_by { _1["t"] }

      it "stores when DataSF added a city result" do
        described_class.record("datasf-entero", city("2026-12-21", "52", "2026-12-23T07:04:17.431Z"), seen)
        expect(stored("datasf-entero")["2026-12-21"]).to eq("t" => "2026-12-21", "value" => "52", "over" => false, "kind" => "measured",
                                                             "addedAt" => "2026-12-23T07:04:17Z")
      end

      it "stores when a city result was first seen only if DataSF gives no time for it" do
        described_class.record("datasf-entero", city("2026-12-14", "<10"), seen - 1.hour)
        described_class.record("datasf-entero", city("2026-12-21", "52"), seen)
        expect(stored("datasf-entero")["2026-12-21"]).to include("firstSeenAt" => "2026-12-23T07:56:00Z", "notSeenAt" => "2026-12-23T06:56:00Z")
      end

      it "stores when a Surfrider result was sampled and first seen, and the last fetch without it" do
        described_class.record("bwtf-surfrider", surfrider("2026-12-24", 10.0), Time.utc(2026, 12, 27, 21, 55, 59))
        described_class.record("bwtf-surfrider", surfrider("2026-12-26", 384.0), Time.utc(2026, 12, 27, 22, 55, 55))
        expect(stored("bwtf-surfrider")["2026-12-26"]).to include("t" => "2026-12-26", "sampledAt" => "2026-12-26T20:30:00Z",
                                                                  "firstSeenAt" => "2026-12-27T22:55:55Z",
                                                                  "notSeenAt" => "2026-12-27T21:55:59Z")
      end

      it "leaves the report time out on a source's first fetch, when results were already there" do
        described_class.record("bwtf-surfrider", surfrider("2026-12-24", 10.0), seen)
        expect(stored("bwtf-surfrider")["2026-12-24"].keys).not_to include("firstSeenAt", "notSeenAt")
      end

      it "keeps the first report time when the result is fetched again" do
        described_class.record("datasf-entero", city("2026-12-21", "52", "2026-12-23T07:04:17.431Z"), seen)
        first = stored("datasf-entero")
        described_class.record("datasf-entero", city("2026-12-21", "52", "2026-12-25T07:04:17.431Z"), seen + 3.days)
        described_class.record("datasf-entero", city("2026-12-21", "52"), seen + 4.days)
        expect(stored("datasf-entero")).to eq first
      end

      it "doesn't guess a report time for a stored result that has none" do
        described_class.record("bwtf-surfrider", surfrider("2026-12-24", 10.0), seen)
        described_class.record("bwtf-surfrider", surfrider("2026-12-24", 10.0), seen + 1.hour)
        expect(stored("bwtf-surfrider")["2026-12-24"]).not_to have_key("firstSeenAt")
      end

      it "keeps the report time of a corrected result, and stores when the correction was seen" do
        described_class.record("datasf-entero", city("2026-12-21", "52", "2026-12-23T07:04:17.431Z"), seen)
        described_class.record("datasf-entero", city("2026-12-21", "520", "2026-12-24T07:04:17.431Z"), seen + 1.day)
        described_class.record("datasf-entero", city("2026-12-21", "520", "2026-12-24T07:04:17.431Z"), seen + 2.days)
        expect(stored("datasf-entero")["2026-12-21"]).to include("value" => "520", "over" => true, "addedAt" => "2026-12-23T07:04:17Z",
                                                                  "correctedAt" => "2026-12-24T07:56:00Z")
      end

      it "keeps the time sampled when the source stops giving it" do
        described_class.record("bwtf-surfrider", surfrider("2026-12-24", 10.0), seen)
        described_class.record("bwtf-surfrider", surfrider("2026-12-24", 10.0, time: nil), seen + 1.hour)
        expect(stored("bwtf-surfrider")["2026-12-24"]).to include("sampledAt" => "2026-12-24T20:30:00Z")
      end

      it "doesn't change what v1/latest.json shows" do
        described_class.record("datasf-entero", city("2026-12-21", "52", "2026-12-23T07:04:17.431Z"), seen)
        described_class.record("bwtf-surfrider", surfrider("2026-12-24", 10.0), seen)
        quality = LatestPayload.build["quality"]
        expect(quality["citySamples"]).to eq [{ "date" => "2026-12-21", "value" => "52", "over" => false }]
        expect(quality["surfrider"].keys).to contain_exactly("value", "date", "over", "caution", "stale", "limit", "cautionAt")
      end
    end

    it "merges the Bay map's events station by station" do
      a = ->(t, v) { { "t" => t, "station" => "A", "v" => v, "kind" => "prediction" } }
      b = ->(t, v) { { "t" => t, "station" => "B", "v" => v, "kind" => "prediction" } }
      merged = described_class.merge([a.("01", 1), b.("01", 1), b.("02", 2)], [a.("01", 10), a.("02", 20)])
      expect(merged).to eq [a.("01", 10), b.("01", 1), a.("02", 20), b.("02", 2)]
    end

    it "reads a raw snapshot's fetch time from its folder name, in UTC" do
      expect(described_class.snapshot_time(dir.join("raw/2026/12/17/0256Z"))).to eq Time.utc(2026, 12, 17, 2, 56)
    end

    it "flags sources that haven't succeeded within their window" do
      now = Time.utc(2026, 12, 13, 19, 55)
      ok = ->(source, at) { described_class.write(described_class.folder(source).join("status.json"), { "lastSuccess" => at.iso8601 }) }
      (Sources::Fetch.source_names + ["noaa-bay-currents"]).each { ok.(_1, now - 1.hour) }
      ok.("nws-grid", now - 4.hours)
      expect(described_class.stale(now).keys).to eq ["nws-grid"]
    end

    describe "data:present" do
      before do
        Rails.application.load_tasks unless Rake::Task.task_defined?("data:check")
        system("git", "init", "--quiet", dir.to_s, exception: true)
      end

      def commit = system("git", "-C", dir.to_s, "-c", "user.name=Test", "-c", "user.email=test@example.com", "commit", "--quiet", "--allow-empty", "-m", "Data", exception: true)
      def present = Rake::Task["data:present"].execute

      it "refuses to publish when the currents, tides or weather have nothing stored" do
        commit
        described_class::NEEDED.each { described_class.write_month(described_class.folder(_1).join("2026-12.jsonl"), { "a" => [{ "t" => "2026-12-01" }] }) }
        expect { present }.not_to raise_error
        FileUtils.rm_rf(described_class.folder("noaa-tide-hilo"))
        expect { present }.to raise_error(SystemExit).and output(/noaa-tide-hilo/).to_stderr
      end

      it "lets a new repository publish before anything is stored" do
        expect { present }.to output(/new/).to_stdout
      end
    end

    describe "the beach status's newest day" do
      def replay(*days) = JSON.generate("stations" => { Sources::Fetch::BEACH => days.to_h { [_1, "posted"] } })

      it "is old when it's before yesterday in San Francisco, even if the source still answers" do
        described_class.record("bwtf-replay", replay("2026-12-22", "2026-12-23"), Time.utc(2026, 12, 23, 20))
        # 11:59 pm on December 24, then midnight.
        expect(described_class.old_beach_status(Time.utc(2026, 12, 25, 7, 59))).to be_nil
        expect(described_class.old_beach_status(Time.utc(2026, 12, 25, 8, 0))).to eq "2026-12-23"
        # An answer without the beach adds no day, though the fetch succeeds.
        described_class.record("bwtf-replay", '{"ok":false,"stations":{}}', Time.utc(2026, 12, 25, 8))
        expect(described_class.status("bwtf-replay")["lastSuccess"]).to eq "2026-12-25T08:00:00Z"
        expect(described_class.old_beach_status(Time.utc(2026, 12, 25, 8, 0))).to eq "2026-12-23"
      end

      it "is \"none\" when there's no status" do
        expect(described_class.old_beach_status(Time.utc(2026, 12, 25))).to eq "none"
      end

      it "fails data:check on its own" do
        Rails.application.load_tasks unless Rake::Task.task_defined?("data:check")
        allow(described_class).to receive_messages(stale: {}, old_beach_status: "2026-12-20")
        expect { Rake::Task["data:check"].execute }.to raise_error(SystemExit).and output(/newest beach status day is 2026-12-20.*the beach status is old/m).to_stderr
        allow(described_class).to receive(:old_beach_status).and_return(nil)
        expect { Rake::Task["data:check"].execute }.to output("All sources fresh\n").to_stdout
      end
    end
  end
end

RSpec.describe LatestPayload do
  subject(:payload) { described_class.build(series: Sources.from_raw(fixture_raw, fetched_at), summary: summary) }

  let(:summary) { { "fetchedAt" => fixture_manifest["fetchedAt"], "errors" => {} } }

  let(:fetched_at) { Time.zone.parse(fixture_manifest["fetchedAt"]) }

  it "builds every section from the stored series" do
    expect(payload["failed"]).to eq []
    expect(payload.keys).to include("current", "quality", "tide", "waterTemp", "weather", "webcam")
    expect(payload["current"]["events"].map { _1["type"] }.uniq).to all(be_in(%w[flood ebb slack]))
    expect(payload["tide"]["hilo"].first.keys).to eq %w[t type v]
    expect(payload["weather"]["hourly"].first["windMph"]).to be_an(Integer)
    expect(payload["waterTemp"]).to include("name" => "Pier 41")
    expect(payload["weather"]["airQuality"].first).to include("t" => /Z\z/, "v" => a_kind_of(Integer))
  end

  it "shows 48 hours of the past, however much is stored" do
    old = { "t" => (fetched_at - 3.days).utc.iso8601, "v" => 1.0, "kind" => "prediction" }
    series = Sources.from_raw(fixture_raw, fetched_at)
    series["noaa-current-curve"]["curve"].unshift(old)
    p = described_class.build(series: series, summary: summary)
    expect(p["current"]["curve"].first["t"]).to be >= (fetched_at - 48.hours).utc.iso8601
  end

  it "fails only the section whose source is missing" do
    p = described_class.build(series: Sources.from_raw(fixture_raw.except("nws-grid"), fetched_at), summary: summary)
    expect(p["failed"].map { _1["feed"] }).to eq ["weather"]
    expect(p).to include("current")
  end
end
