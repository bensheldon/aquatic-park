# frozen_string_literal: true

# nws-marine-alerts.json is a whole response with no alerts. The ones in nws-marine-alerts-2026-12 have
# the real alerts of a storm, put together from the service's list of past alerts as they stood at each
# file's time.
RSpec.describe Sources::MarineAlerts do
  let(:dir) { Pathname.new(Dir.mktmpdir) }
  let(:none) { FIXTURES.join("nws-marine-alerts.json").read }

  before { allow(Sources).to receive(:path).and_return(dir) }
  after { FileUtils.rm_rf(dir) }

  def storm(time) = FIXTURES.join("nws-marine-alerts-2026-12/#{time}.json").read
  def record(body, at) = Sources.record(described_class::NAME, body, Time.iso8601(at))
  def section = LatestPayload.build["marineAlerts"]
  def spans = section["alerts"].map { _1.values_at("event", "starts", "ends") }

  # A response with one alert, for what the storm didn't have.
  def one(issued, starts, ends, **properties)
    JSON.generate("features" => [{ "properties" => {
      "id" => "a", "status" => "Actual", "messageType" => "Alert", "event" => "Small Craft Advisory", "sent" => issued, "onset" => starts,
      "ends" => ends, "expires" => ends, "parameters" => { "VTEC" => ["/O.NEW.KMTR.SC.Y.0200.000000T0000Z-000000T0000Z/"] }, **properties
    } }])
  end

  it "publishes only small craft advisories, both started and upcoming" do
    record(storm("2026-12-28T2255Z"), "2026-12-28T22:55:00Z")
    expect(section).to eq("zone" => "PZZ530", "checkedAt" => "2026-12-28T22:55:00Z", "alerts" => [
      { "event" => "Small Craft Advisory", "issued" => "2026-12-28T22:43:00Z", "starts" => "2026-12-28T22:43:00Z", "ends" => "2026-12-28T23:00:00Z" },
      { "event" => "Small Craft Advisory", "issued" => "2026-12-28T22:43:00Z", "starts" => "2026-12-29T11:00:00Z", "ends" => "2026-12-29T17:00:00Z" }
    ])
  end

  it "stores the other alerts" do
    record(storm("2026-12-28T2255Z"), "2026-12-28T22:55:00Z")
    stored = Sources.read(described_class::NAME, from: Time.utc(2026, 12, 1))["alerts"].last["alerts"]
    expect(stored.map { _1["event"] }).to include("Gale Warning", "Storm Warning")
  end

  describe "an advisory that a gale warning replaces" do
    let(:advisory) { one("2026-12-20T10:00:00Z", "2026-12-20T10:00:00Z", "2026-12-21T04:00:00Z") }

    def gale(issued, starts, ends) = one(issued, starts, ends, "id" => "b", "event" => "Gale Warning",
                                                               "parameters" => { "VTEC" => ["/O.NEW.KMTR.GL.W.0050.000000T0000Z-000000T0000Z/"] })
    def both(*bodies) = JSON.generate("features" => bodies.flat_map { JSON.parse(_1)["features"] })

    it "ends when the warning starts, not at the fetch that found it" do
      record(advisory, "2026-12-20T10:55:00Z")
      record(gale("2026-12-20T14:10:00Z", "2026-12-20T14:10:00Z", "2026-12-21T04:00:00Z"), "2026-12-20T14:55:00Z")
      expect(spans).to eq [["Small Craft Advisory", "2026-12-20T10:00:00Z", "2026-12-20T14:10:00Z"]]
    end

    it "ends when an upcoming warning starts, and comes back after it" do
      record(both(advisory, gale("2026-12-20T10:00:00Z", "2026-12-20T15:00:00Z", "2026-12-20T21:00:00Z")), "2026-12-20T10:55:00Z")
      expect(spans).to eq [["Small Craft Advisory", "2026-12-20T10:00:00Z", "2026-12-20T15:00:00Z"],
                           ["Small Craft Advisory", "2026-12-20T21:00:00Z", "2026-12-21T04:00:00Z"]]
    end

    it "is gone when it was replaced before it started" do
      record(one("2026-12-20T10:00:00Z", "2026-12-20T20:00:00Z", "2026-12-21T04:00:00Z"), "2026-12-20T10:55:00Z")
      record(gale("2026-12-20T14:10:00Z", "2026-12-20T20:00:00Z", "2026-12-21T04:00:00Z"), "2026-12-20T14:55:00Z")
      expect(spans).to eq []
    end

    it "keeps its time when the warning is canceled before it starts" do
      record(both(advisory, gale("2026-12-20T10:00:00Z", "2026-12-20T15:00:00Z", "2026-12-20T21:00:00Z")), "2026-12-20T10:55:00Z")
      record(advisory, "2026-12-20T11:55:00Z")
      expect(spans).to eq [["Small Craft Advisory", "2026-12-20T10:00:00Z", "2026-12-21T04:00:00Z"]]
    end
  end

  it "keeps the time an advisory really started when updates give a later one" do
    record(one("2026-12-20T10:00:00Z", "2026-12-20T12:00:00Z", "2026-12-21T04:00:00Z"), "2026-12-20T10:55:00Z")
    record(one("2026-12-20T16:00:00Z", "2026-12-20T16:00:00Z", "2026-12-21T06:00:00Z"), "2026-12-20T16:55:00Z")
    expect(spans).to eq [["Small Craft Advisory", "2026-12-20T12:00:00Z", "2026-12-21T06:00:00Z"]]
  end

  it "uses the new start of an alert that moved before it began" do
    record(one("2026-12-20T10:00:00Z", "2026-12-20T20:00:00Z", "2026-12-21T04:00:00Z"), "2026-12-20T10:55:00Z")
    record(one("2026-12-20T14:00:00Z", "2026-12-20T23:00:00Z", "2026-12-21T04:00:00Z"), "2026-12-20T14:55:00Z")
    expect(spans).to eq [["Small Craft Advisory", "2026-12-20T23:00:00Z", "2026-12-21T04:00:00Z"]]
  end

  it "ends an alert canceled while in effect when a fetch no longer has it" do
    record(one("2026-12-20T10:00:00Z", "2026-12-20T10:00:00Z", "2026-12-21T04:00:00Z"), "2026-12-20T10:55:00Z")
    record(none, "2026-12-20T11:55:00Z")
    expect(spans).to eq [["Small Craft Advisory", "2026-12-20T10:00:00Z", "2026-12-20T11:55:00Z"]]
  end

  it "keeps past alerts for 48 hours" do
    record(storm("2026-12-30T2255Z"), "2026-12-30T22:55:00Z")
    record(none, "2026-12-31T12:55:00Z")
    expect(spans.last).to eq ["Small Craft Advisory", "2026-12-30T23:00:00Z", "2026-12-31T11:00:00Z"]
    record(none, "2027-01-02T12:55:00Z")
    expect(section).to eq("zone" => "PZZ530", "checkedAt" => "2027-01-02T12:55:00Z", "alerts" => [])
  end

  it "keeps the last alerts and their check time when a fetch fails" do
    record(storm("2026-12-30T2255Z"), "2026-12-30T22:55:00Z")
    before = section
    record(RuntimeError.new("503"), "2026-12-30T23:55:00Z")
    expect(section).to eq before
    expect(LatestPayload.build["failed"]).to include("source" => "nws-marine-alerts", "error" => "503")
  end

  it "counts an error message as a failed fetch, not as no alerts" do
    expect(record('{"title":"Unexpected Problem","status":500}', "2026-12-30T22:55:00Z")).to be_a(KeyError)
    expect(section).to be_nil
  end

  it "ignores canceled and test alerts" do
    [{ "messageType" => "Cancel" }, { "status" => "Test" }].each do |change|
      body = one("2026-12-20T10:00:00Z", "2026-12-20T10:00:00Z", "2026-12-21T04:00:00Z", **change)
      expect(described_class.parse(body, Time.utc(2026, 12, 20, 11))["alerts"].first["alerts"]).to eq []
    end
  end

  it "stores a statement, which has no end or code, but doesn't publish it" do
    record(one("2026-12-20T10:00:00Z", "2026-12-20T10:00:00Z", nil, "event" => "Marine Weather Statement", "expires" => "2026-12-20T12:00:00Z",
                                                                  "parameters" => {}), "2026-12-20T10:55:00Z")
    stored = Sources.read(described_class::NAME, from: Time.utc(2026, 12, 1))["alerts"].last["alerts"]
    expect(stored).to match [include("id" => "a", "event" => "Marine Weather Statement")]
    expect(section["alerts"]).to eq []
  end
end
