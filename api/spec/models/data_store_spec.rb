# frozen_string_literal: true

RSpec.describe DataStore do
  let(:dir) { Pathname.new(Dir.mktmpdir) }

  before { allow(described_class).to receive(:path).and_return(dir) }
  after { FileUtils.rm_rf(dir) }

  let(:now) { Time.utc(2026, 12, 13, 19, 55) }

  it "writes a gzipped snapshot and the latest copy, and reads it back" do
    described_class.write({ "bwtf-replay" => '{"a":1}', "serc-embed" => "<html>" }, now)
    snapshot = described_class.path.join("raw/2026/12/13/1955Z")
    expect(Zlib::GzipReader.open(snapshot.join("bwtf-replay.json.gz"), &:read)).to eq '{"a":1}'
    expect(snapshot.join("serc-embed.html.gz")).to exist

    raw, manifest = described_class.latest
    expect(raw).to eq("bwtf-replay" => '{"a":1}', "serc-embed" => "<html>")
    expect(manifest).to include("fetchedAt" => "2026-12-13T19:55:00Z", "errors" => {})
  end

  it "keeps the previous latest file when a source fails" do
    described_class.write({ "bwtf-replay" => '{"a":1}' }, now)
    described_class.write({ "bwtf-replay" => RuntimeError.new("503") }, now + 1.hour)
    raw, manifest = described_class.latest
    expect(raw["bwtf-replay"]).to eq '{"a":1}'
    expect(manifest["errors"]).to eq("bwtf-replay" => "503")
  end

  it "flags sources that haven't succeeded within their window" do
    described_class.write(Feeds.fetch_raw_names.to_h { [_1, "{}"] }.merge("noaa-bay-currents" => "{}"), now - 4.hours)
    described_class.write(Feeds.fetch_raw_names.to_h { [_1, "{}"] }.merge("nws-grid" => RuntimeError.new("503")), now)
    expect(described_class.stale_sources(now).keys).to eq ["nws-grid"]
  end

  it "uses a source's own fetchedAt when sources.json hasn't recorded it yet" do
    FileUtils.mkdir_p(dir.join("latest"))
    dir.join("latest/noaa-bay-currents.json").write({ fetchedAt: (now - 5.hours).iso8601 }.to_json)
    dir.join("latest/sources.json").write(Feeds.fetch_raw_names.to_h { [_1, now.iso8601] }.to_json)
    expect(described_class.stale_sources(now)).to be_empty
  end
end
