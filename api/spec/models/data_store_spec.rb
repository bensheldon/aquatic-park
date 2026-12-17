# frozen_string_literal: true

RSpec.describe DataStore do
  let(:dir) { Pathname.new(Dir.mktmpdir) }

  before { allow(described_class).to receive(:path).and_return(dir) }
  after { FileUtils.rm_rf(dir) }

  let(:now) { Time.utc(2026, 12, 13, 19, 55) }

  it "writes a plain snapshot and the latest copy, and reads it back" do
    described_class.write({ "bwtf-replay" => '{"a":1}', "serc-embed" => "<html>" }, now)
    snapshot = described_class.path.join("raw/2026/12/13/1955Z")
    expect(snapshot.join("bwtf-replay.json").read).to eq '{"a":1}'
    expect(snapshot.join("serc-embed.html")).to exist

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

  it "reads a snapshot's fetch time from its folder name, in UTC" do
    expect(described_class.snapshot_time(dir.join("raw/2026/12/17/0256Z"))).to eq Time.utc(2026, 12, 17, 2, 56)
  end
end
