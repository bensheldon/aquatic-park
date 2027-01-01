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

  it "publishes alerts that have started and ones that start later" do
    record(storm("2026-12-28T2255Z"), "2026-12-28T22:55:00Z")
    expect(section).to include("zone" => "PZZ530", "checkedAt" => "2026-12-28T22:55:00Z")
    expect(section["alerts"].first).to eq("event" => "Small Craft Advisory", "issued" => "2026-12-28T22:43:00Z",
                                          "starts" => "2026-12-28T22:43:00Z", "ends" => "2026-12-28T23:00:00Z")
    expect(spans.drop(1)).to eq [["Small Craft Advisory", "2026-12-29T11:00:00Z", "2026-12-29T17:00:00Z"],
                                 ["Gale Warning", "2026-12-29T17:00:00Z", "2026-12-29T23:00:00Z"],
                                 ["Storm Warning", "2026-12-29T23:00:00Z", "2026-12-30T11:00:00Z"]]
  end

  it "drops an alert canceled before it started, and uses an extended one's new end" do
    record(storm("2026-12-28T2255Z"), "2026-12-28T22:55:00Z")
    record(storm("2026-12-29T1055Z"), "2026-12-29T10:55:00Z")
    expect(spans.map(&:first)).not_to include("Storm Warning")
    expect(spans).to include(["Gale Warning", "2026-12-29T17:00:00Z", "2026-12-30T17:00:00Z"])
  end

  it "keeps the time an alert really started when updates give a later one" do
    record(storm("2026-12-29T1055Z"), "2026-12-29T10:55:00Z")
    record(storm("2026-12-30T2255Z"), "2026-12-30T22:55:00Z")
    expect(spans).to include(["Gale Warning", "2026-12-29T17:00:00Z", "2026-12-30T23:00:00Z"])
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

  it "stores a statement, which has no end or code, but publishes only wind alerts" do
    record(one("2026-12-20T10:00:00Z", "2026-12-20T10:00:00Z", nil, "event" => "Marine Weather Statement", "expires" => "2026-12-20T12:00:00Z",
                                                                  "parameters" => {}), "2026-12-20T10:55:00Z")
    stored = Sources.read(described_class::NAME, from: Time.utc(2026, 12, 1))["alerts"].last["alerts"]
    expect(stored).to match [include("id" => "a", "event" => "Marine Weather Statement")]
    expect(section["alerts"]).to eq []
  end
end
