# frozen_string_literal: true

RSpec.describe History do
  let(:now) { Time.utc(2026, 12, 16, 12) }
  def pt(hours_ago, v) = { "t" => (now - hours_ago.hours).iso8601, "v" => v }

  it "puts kept points before the fresh series, and fresh values win where they overlap" do
    kept = [pt(10, 1), pt(5, 2), pt(2, 3)]
    fresh = [pt(3, 30), pt(0, 40)]
    expect(described_class.combine(kept, fresh, now)).to eq [pt(10, 1), pt(5, 2), pt(3, 30), pt(0, 40)]
  end

  it "drops anything older than 48 hours" do
    expect(described_class.combine([pt(50, 1), pt(47, 2)], [pt(0, 3)], now)).to eq [pt(47, 2), pt(0, 3)]
  end

  it "keeps building the past across fetches" do
    history = {}
    history = described_class.merge(history, { "waterTemp" => { "history" => [pt(6, 1), pt(0, 2)] } }, now)
    later = now + 6.hours
    fresh = { "waterTemp" => { "history" => [{ "t" => later.iso8601, "v" => 3 }] } }
    history = described_class.merge(history, fresh, later)
    expect(history["waterTemp.history"].map { _1["v"] }).to eq [1, 2, 3]

    sections = { "waterTemp" => { "history" => [{ "t" => later.iso8601, "v" => 3 }] }, "weather" => { "windMph" => [] } }
    described_class.apply(sections, history, later)
    expect(sections.dig("waterTemp", "history").map { _1["v"] }).to eq [1, 2, 3]
  end
end
